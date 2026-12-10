const money = new Intl.NumberFormat('es-AR', { style: 'currency', currency: 'ARS' })

export const fmtMoney = (n) => money.format(Number(n) || 0)

// Acepta "1.234,50", "1234,5" o "1234.5"
export function parseNumber(value) {
  if (value === null || value === undefined) return NaN
  let s = String(value).trim().replace(/\s|\$/g, '')
  if (s === '') return NaN
  if (s.includes(',')) s = s.replace(/\./g, '').replace(',', '.')
  return Number(s)
}

export const fmtDateTime = (iso) =>
  new Date(iso).toLocaleString('es-AR', { dateStyle: 'short', timeStyle: 'short' })

export const fmtTime = (iso) =>
  new Date(iso).toLocaleTimeString('es-AR', { hour: '2-digit', minute: '2-digit' })

export const METHOD_LABEL = {
  efectivo: 'Efectivo',
  debito: 'Débito',
  credito: 'Crédito',
  transferencia: 'Transf. / QR',
  mixto: 'Efectivo + Transf.',
}

/** Medios de pago de una venta: [[medio, monto], ...]. La mixta se reparte en efectivo y transferencia. */
export function saleParts(s) {
  if (s.payment_method !== 'mixto') return [[s.payment_method, Number(s.total)]]
  const cash = Number(s.cash_part) || 0
  return [
    ['efectivo', cash],
    ['transferencia', Number(s.total) - cash],
  ]
}

/** ¿La venta se pagó (toda o una parte) con ese medio? La mixta cuenta como efectivo y como transferencia. */
export const saleHasMethod = (s, m) => !m || saleParts(s).some(([pm, t]) => pm === m && t > 0)

/** Cuánto de la venta se pagó con ese medio (sin medio: el total). */
export const saleAmountFor = (s, m) =>
  !m ? Number(s.total) : saleParts(s).reduce((sum, [pm, t]) => (pm === m ? sum + t : sum), 0)

/** Texto del medio de pago para listados (en la mixta muestra cuánto fue de cada uno). */
export function saleMethodText(s) {
  if (s.payment_method !== 'mixto') return METHOD_LABEL[s.payment_method] || s.payment_method
  const [[, cash], [, transf]] = saleParts(s)
  return `Efectivo ${fmtMoney(cash)} + Transf. ${fmtMoney(transf)}`
}

// ---------- Cantidades: unidades o kilos (productos por peso) ----------

const kg = new Intl.NumberFormat('es-AR', { maximumFractionDigits: 3 })

/** Cantidad legible: "3" (unidades), "250 g" o "1,5 kg" si el producto se vende por peso. */
export function fmtQty(qty, byWeight) {
  const n = Number(qty) || 0
  if (!byWeight) return String(Math.round(n * 1000) / 1000)
  if (Math.abs(n) < 1) return `${Math.round(n * 1000)} g`
  return `${kg.format(n)} kg`
}

/** Redondea a gramos para evitar errores de coma flotante (0,1 + 0,2). */
export const roundKg = (n) => Math.round(n * 1000) / 1000

// ---------- Vencimientos (fecha "AAAA-MM-DD", sin hora) ----------

export const SOON_DAYS = 30 // "por vencer": dentro de estos días

/** "2026-11-20" → "20/11/2026" */
export function fmtDate(ymd) {
  if (!ymd) return ''
  const [y, m, d] = ymd.split('-')
  return `${d}/${m}/${y}`
}

/** Días que faltan para la fecha (0 = hoy, negativo = ya venció). */
export function daysUntil(ymd) {
  const [y, m, d] = ymd.split('-').map(Number)
  const now = new Date()
  return Math.round((new Date(y, m - 1, d) - new Date(now.getFullYear(), now.getMonth(), now.getDate())) / 86400000)
}

/** Texto corto y nivel de alerta del vencimiento: { text, level: 'neg' | 'warn' | '' } */
export function expiryInfo(ymd) {
  if (!ymd) return null
  const n = daysUntil(ymd)
  const text =
    n < 0 ? `Venció el ${fmtDate(ymd)}` : n === 0 ? 'Vence hoy' : n === 1 ? 'Vence mañana' : `Vence el ${fmtDate(ymd)} (${n} días)`
  return { text, days: n, level: n <= 7 ? 'neg' : n <= SOON_DAYS ? 'warn' : '' }
}
