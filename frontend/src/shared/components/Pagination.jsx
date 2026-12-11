import { AppIcon } from '../icons/AppIcon'
import './pagination.css'

function visiblePages(page, totalPages) {
  const pages = new Set([1, totalPages, page - 1, page, page + 1])
  return [...pages].filter((value) => value >= 1 && value <= totalPages).sort((a, b) => a - b)
}

export function Pagination({ page, total, pageSize, onPageChange, itemLabel = 'resultados' }) {
  const totalPages = Math.max(1, Math.ceil(total / pageSize))
  if (!total) return null

  const pages = visiblePages(page, totalPages)
  const first = (page - 1) * pageSize + 1
  const last = Math.min(page * pageSize, total)

  return <nav aria-label={`Paginación de ${itemLabel}`} className="pagination">
    <span className="pagination__summary">{first}–{last} de {total} {itemLabel}</span>
    <div className="pagination__controls">
      <button aria-label="Página anterior" className="pagination__button" disabled={page <= 1} onClick={() => onPageChange(page - 1)} type="button"><AppIcon name="arrow-left-01" size={17} /></button>
      {pages.map((value, index) => <span className="pagination__page-group" key={value}>{index > 0 && value - pages[index - 1] > 1 && <span aria-hidden="true" className="pagination__ellipsis">…</span>}<button aria-current={value === page ? 'page' : undefined} aria-label={`Página ${value}`} className={`pagination__button ${value === page ? 'pagination__button--current' : ''}`} onClick={() => onPageChange(value)} type="button">{value}</button></span>)}
      <button aria-label="Página siguiente" className="pagination__button" disabled={page >= totalPages} onClick={() => onPageChange(page + 1)} type="button"><AppIcon name="arrow-right-01" size={17} /></button>
    </div>
  </nav>
}
