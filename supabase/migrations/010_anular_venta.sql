-- Anular una venta (por ejemplo, cobró en efectivo y al final paga por transferencia).
-- Devuelve el stock de cada producto, deja anotado el movimiento y borra la venta
-- (los detalles se borran solos por on delete cascade).
-- Solo se pueden anular ventas de la caja que está abierta: si la caja ya se cerró,
-- el arqueo guardado quedaría mal.

create or replace function public.cancel_sale(p_sale_id bigint)
returns json
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_session_id bigint;
  v_sale       public.sales%rowtype;
  v_item       public.sale_items%rowtype;
begin
  v_session_id := public.lock_open_cash_session();

  select * into v_sale from public.sales where id = p_sale_id for update;
  if not found then
    raise exception 'Esa venta no existe (quizás ya se anuló)';
  end if;

  if v_session_id is null or v_sale.session_id is distinct from v_session_id then
    raise exception 'Solo se pueden anular ventas de la caja que está abierta';
  end if;

  for v_item in select * from public.sale_items where sale_id = p_sale_id loop
    if v_item.product_id is not null then
      update public.products
      set stock = stock + v_item.quantity, updated_at = now()
      where id = v_item.product_id;

      if found then
        insert into public.stock_movements (product_id, type, quantity, note)
        values (v_item.product_id, 'entrada', v_item.quantity, 'Venta #' || p_sale_id || ' anulada');
      end if;
    end if;
  end loop;

  delete from public.sales where id = p_sale_id;

  return json_build_object('sale_id', p_sale_id, 'total', v_sale.total);
end;
$$;

revoke execute on function public.cancel_sale(bigint) from public, anon;
grant execute on function public.cancel_sale(bigint) to authenticated;
