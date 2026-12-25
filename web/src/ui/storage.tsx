import { TriangleAlert } from 'lucide-react'
import { useState } from 'react'
import { repository } from '../app'
import { useStore } from '../data/store'
import { tr } from '../domain/lang'
import { EmptyState } from './components'
import { backupFileName, shareOrDownload } from './files'

/** Instead of the app when the journal can't be read. Nothing is written until it could be. */
export function LoadError({ message, onRetry }: { message: string; onRetry: () => void }) {
  return (
    <div className="screen" role="alert">
      <EmptyState icon={TriangleAlert} title={tr("Your journal can't be read right now")}
        message={tr("Nothing was changed or deleted. Try again. If that doesn't help, close BrewCurve everywhere and open it again.")}
        action={<>
          <button className="btn tinted" onClick={onRetry}>{tr('Try again')}</button>
          <div className="small muted">{message}</div>
        </>} />
    </div>
  )
}

/** Stays above every screen while changes can't be saved. */
export function SaveNotice() {
  const problem = useStore(repository.saveProblem)
  const [busy, setBusy] = useState(false)
  if (!problem) return null

  const run = async (action: () => Promise<void>) => {
    setBusy(true)
    try {
      await action()
    } catch (error) {
      window.alert(tr('Backup failed: {error}', { error: error instanceof Error ? error.message : String(error) }))
    } finally {
      setBusy(false)
    }
  }
  const exportBackup = async () => {
    let text: string
    try {
      text = await repository.exportBackup()
    } catch {
      text = await repository.exportBackup(true)
      window.alert(tr("Some curves can't be read right now and are missing from this backup."))
    }
    await shareOrDownload(backupFileName(), text)
  }

  return (
    <div className="save-notice" role="alert">
      <div className="notice">
        <div className="row top">
          <TriangleAlert size={18} color="var(--warn)" />
          <span className="grow">{problem === 'memory' ? tr("This browser doesn't let BrewCurve save anything. Your journal is gone when you close the app, so export a backup before.")
            : problem === 'full' ? tr("Your last changes aren't saved: the storage is full. Free up some space and try again, or export a backup before you close the app.")
              : tr("Your last changes aren't saved. Try again, or export a backup before you close the app.")}</span>
        </div>
        <div className="row">
          {problem !== 'memory' && <button className="btn tinted" disabled={busy} onClick={() => void run(() => repository.save())}>{tr('Try again')}</button>}
          <button className="btn" disabled={busy} onClick={() => void run(exportBackup)}>{tr('Export backup')}</button>
        </div>
      </div>
    </div>
  )
}
