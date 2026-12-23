import { Trash2 } from 'lucide-react'
import { goBack, repository } from '../app'
import { useStore } from '../data/store'
import { formatDate } from '../domain/format'
import { tr } from '../domain/lang'
import { beanDisplayName } from '../domain/models'
import { TRASH_DAYS, trashDaysLeft } from '../domain/trash'
import { Card, EmptyState, TopBar } from './components'

/** "Brew deleted · Undo", over every screen. */
export function UndoBar() {
  const id = useStore(repository.justDeleted)
  const entry = useStore(repository.data).deletedBrews.find((d) => d.brew.id === id)
  if (!entry) return null
  return (
    <div className="undo-bar" role="status">
      <Trash2 size={18} color="var(--warn)" />
      <span className="grow ellipsis">{tr('{name} deleted', { name: entry.brew.recipeName })}</span>
      <button className="link" onClick={() => repository.restoreBrew(entry.brew.id)}>{tr('Undo')}</button>
    </div>
  )
}

/** The brews deleted in the last 30 days, to bring back. */
export function RecentlyDeleted() {
  const data = useStore(repository.data)
  const now = Date.now()
  return (
    <div className="screen">
      <TopBar title={tr('Recently deleted')} onBack={() => goBack('/journal')} />
      {data.deletedBrews.length === 0 ? (
        <EmptyState icon={Trash2} title={tr('Nothing deleted')} message={tr('Brews you delete stay here for {n} days.', { n: TRASH_DAYS })} />
      ) : (
        <div className="content">
          {data.deletedBrews.map(({ brew, deletedAt }) => {
            const left = trashDaysLeft(deletedAt, now)
            const bean = data.beans.find((b) => b.id === brew.beanId)
            return (
              <Card key={brew.id}>
                <div className="row">
                  <div className="grow">
                    <div className="title ellipsis">{brew.recipeName}</div>
                    {bean && <div className="small muted ellipsis">{beanDisplayName(bean)}</div>}
                    <div className="small muted">{formatDate(brew.date, true)} · {tr(left === 1 ? '{n} day left' : '{n} days left', { n: left })}</div>
                  </div>
                  <button className="btn tinted" onClick={() => repository.restoreBrew(brew.id)}>{tr('Restore')}</button>
                  <button className="icon-btn" aria-label={tr('Delete {name} for good', { name: brew.recipeName })} onClick={() => {
                    if (window.confirm(tr('Delete this brew for good? This cannot be undone.'))) repository.purgeBrews([brew.id])
                  }}><Trash2 size={18} className="muted" /></button>
                </div>
              </Card>
            )
          })}
          <div className="small muted" style={{ textAlign: 'center' }}>{tr('Deleted brews stay here for {n} days.', { n: TRASH_DAYS })}</div>
        </div>
      )}
    </div>
  )
}
