import { fmtMoney, METHOD_LABEL, saleAmountFor, saleHasMethod } from '../lib/format'

const ORDER = ['efectivo', 'debito', 'credito', 'transferencia']

/**
 * Botones para ver solo las ventas de un medio de pago (Todas / Efectivo / Transf. / ...).
 * Abajo muestra cuántas ventas hay con ese medio y cuánto suman.
 * La venta mixta aparece en Efectivo y en Transferencia, cada una con su parte.
 */
export default function FiltroPago({ sales, value, onChange }) {
  const present = ORDER.filter((m) => sales.some((s) => saleHasMethod(s, m)))
  if (!present.length) return null
  const shown = sales.filter((s) => saleHasMethod(s, value))
  const sum = shown.reduce((acc, s) => acc + saleAmountFor(s, value), 0)

  return (
    <div className="filtro-pago">
      <div className="chips">
        <button className={!value ? 'active' : ''} onClick={() => onChange(null)}>
          Todas
        </button>
        {present.map((m) => (
          <button key={m} className={value === m ? 'active' : ''} onClick={() => onChange(m)}>
            {METHOD_LABEL[m] || m}
          </button>
        ))}
      </div>
      {value && (
        <p className="muted">
          {shown.length} {shown.length === 1 ? 'venta' : 'ventas'} en {METHOD_LABEL[value] || value}:{' '}
          <strong>{fmtMoney(sum)}</strong>
        </p>
      )}
    </div>
  )
}
