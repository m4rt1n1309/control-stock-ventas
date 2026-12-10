-- Pago mixto: una parte en efectivo y el resto por transferencia / QR.
-- La venta queda con payment_method = 'mixto' y cash_part = lo que pagó en efectivo.
-- Lo transferido es total - cash_part.

alter table public.sales add column if not exists cash_part numeric(12,2);

-- Cambia la firma (nuevo parámetro p_cash_part): se borra la vieja para que no queden dos
drop function if exists public.register_sale(jsonb, numeric, text);

create or replace function public.register_sale(
  p_items jsonb,
  p_paid numeric default null,
  p_payment_method text default 'efectivo',
  p_cash_part numeric default null
) returns json
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_session_id bigint;
  v_sale_id  bigint;
  v_total    numeric(12,2) := 0;
  v_item     jsonb;
  v_product  public.products%rowtype;
  v_qty      numeric(12,3);
  v_subtotal numeric(12,2);
  v_method   text := coalesce(p_payment_method, 'efectivo');
begin
  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'La venta no tiene productos';
  end if;

  if v_method = 'mixto' and (p_cash_part is null or p_cash_part <= 0) then
    raise exception 'Poné cuánto paga en efectivo';
  end if;

  v_session_id := public.lock_open_cash_session();
  if v_session_id is null then
    raise exception 'La caja está cerrada. Abrila para poder vender.';
  end if;

  insert into public.sales (total, paid, payment_method, session_id)
  values (0, p_paid, v_method, v_session_id)
  returning id into v_sale_id;

  for v_item in select * from jsonb_array_elements(p_items) loop
    v_qty := round((v_item->>'quantity')::numeric, 3);
    if v_qty is null or v_qty <= 0 then
      raise exception 'Cantidad inválida';
    end if;

    select * into v_product
    from public.products
    where id = (v_item->>'product_id')::uuid
    for update;

    if not found then
      raise exception 'Producto no encontrado: %', v_item->>'product_id';
    end if;

    if not v_product.sold_by_weight and v_qty <> trunc(v_qty) then
      raise exception '"%" se vende por unidad, no por peso', v_product.name;
    end if;

    if v_product.stock < v_qty then
      raise exception 'No hay stock suficiente de "%": quedan %', v_product.name, greatest(v_product.stock, 0)::float8;
    end if;

    v_subtotal := round(v_product.sale_price * v_qty, 2);

    insert into public.sale_items (sale_id, product_id, name, quantity, unit_price, subtotal, sold_by_weight)
    values (v_sale_id, v_product.id, v_product.name, v_qty, v_product.sale_price, v_subtotal, v_product.sold_by_weight);

    update public.products
    set stock = stock - v_qty, updated_at = now()
    where id = v_product.id;

    insert into public.stock_movements (product_id, type, quantity, note)
    values (v_product.id, 'venta', -v_qty, 'Venta #' || v_sale_id);

    v_total := v_total + v_subtotal;
  end loop;

  if v_method = 'mixto' and p_cash_part >= v_total then
    raise exception 'En pago mixto el efectivo tiene que ser menos que el total';
  end if;

  update public.sales
  set total = v_total,
      cash_part = case when v_method = 'mixto' then round(p_cash_part, 2) end,
      change_given = case when p_paid is not null then p_paid - v_total end
  where id = v_sale_id;

  return json_build_object('sale_id', v_sale_id, 'total', v_total);
end;
$$;

revoke execute on function public.register_sale(jsonb, numeric, text, numeric) from public, anon;
grant execute on function public.register_sale(jsonb, numeric, text, numeric) to authenticated;

-- Resumen de caja: la parte en efectivo de un pago mixto suma al efectivo,
-- y el resto a transferencia.
create or replace function public.cash_session_summary(p_session_id bigint)
returns json
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  s        public.cash_sessions%rowtype;
  v_count  integer;
  v_total  numeric(12,2);
  v_cash   numeric(12,2);
  v_by     jsonb;
  v_in     numeric(12,2);
  v_out    numeric(12,2);
begin
  select * into s from public.cash_sessions where id = p_session_id;
  if not found then
    raise exception 'Caja no encontrada';
  end if;

  select count(*), coalesce(sum(total), 0)
  into v_count, v_total
  from public.sales where session_id = p_session_id;

  -- Cada venta repartida por medio de pago (la mixta cuenta en dos)
  with partes as (
    select case when payment_method = 'mixto' then 'efectivo' else payment_method end as m,
           case when payment_method = 'mixto' then coalesce(cash_part, 0) else total end as t
    from public.sales where session_id = p_session_id
    union all
    select 'transferencia', total - coalesce(cash_part, 0)
    from public.sales where session_id = p_session_id and payment_method = 'mixto'
  )
  select coalesce(jsonb_object_agg(m, t), '{}'::jsonb),
         coalesce(sum(t) filter (where m = 'efectivo'), 0)
  into v_by, v_cash
  from (select m, sum(t) as t from partes group by m having sum(t) <> 0) x;

  select coalesce(sum(amount) filter (where type = 'ingreso'), 0),
         coalesce(sum(amount) filter (where type = 'egreso'), 0)
  into v_in, v_out
  from public.cash_movements where session_id = p_session_id;

  return json_build_object(
    'session_id', s.id,
    'opening_amount', s.opening_amount,
    'sales_count', v_count,
    'total_sales', v_total,
    'by_method', v_by,
    'cash_sales', v_cash,
    'cash_in', v_in,
    'cash_out', v_out,
    'expected_cash', s.opening_amount + v_cash + v_in - v_out
  );
end;
$$;
