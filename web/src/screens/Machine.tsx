import { Check, Coffee, Gauge, Minus, Plus, RefreshCw, Send, Star, TriangleAlert, WifiOff } from 'lucide-react'
import { useEffect, useState } from 'react'
import { espressoSetup, machine, navigate, pressure } from '../app'
import { useStore } from '../data/store'
import type { MachineProfileSummary } from '../domain/models'
import type { Recipe } from '../domain/recipe'
import { num1, tr } from '../domain/lang'
import { MACHINE_MODES, gaggiMateUrl, isBrewing } from '../machine/gaggimate'
import { type MachineKind, machineBlockedByHttps } from '../machine/machineManager'
import { CONNECTION_LABELS, bluetoothSupported } from '../scale/scaleManager'
import { Card, Chip, SectionHeader, Sheet, Stat, Toggle } from '../ui/components'

function connectionText(): string {
  const state = machine.state.get()
  switch (state.connection) {
    case 'off': return tr('Off')
    case 'connecting': return tr('Connecting…')
    case 'connected': return isBrewing(state.status) ? tr('Brewing') : tr('Connected')
    case 'unreachable': return tr('Offline')
  }
}

/** Status and controls on the Brew tab for espresso recipes. */
export function MachineCard({ recipe, dose, temperature }: { recipe: Recipe; dose: number; temperature: number }) {
  const state = useStore(machine.state)
  const status = state.status
  const connected = state.connection === 'connected'

  return (
    <Card>
      <div className="row">
        <Coffee size={20} className="accent" />
        <span className="title grow">{machine.displayName}</span>
        <span className="badge">{connectionText()}</span>
      </div>
      <PressureRow />
      {state.kind === 'none' && (
        <>
          <div className="small muted">
            {tr('Connect a GaggiMate or Decent DE1 to record pressure and temperature, start shots and follow profiles.')}
          </div>
          <button className="link" onClick={() => navigate('/settings')}>
            {tr('Set up machine')}
          </button>
        </>
      )}
      {state.kind !== 'none' && !connected && (
        <>
          <div className="small muted">
            {state.kind === 'gaggimate' && machineBlockedByHttps()
              ? httpsHint()
              : state.connection === 'connecting'
                ? tr('Connecting to {machine}…', { machine: machine.displayName })
                : tr("Can't reach {machine}. Is it switched on?", { machine: machine.displayName })}
          </div>
          <button className="link" onClick={() => navigate('/settings')}>
            {tr('Machine settings')}
          </button>
        </>
      )}
      {connected && (
        <>
          <div className="stats">
            <Stat value={status.temperature != null ? `${num1(status.temperature)}°` : '–'} label={tr('Boiler')} />
            <Stat value={status.targetTemperature != null ? `${Math.round(status.targetTemperature)}°` : '–'} label={tr('Target')} />
            <Stat value={status.profile ?? '–'} label={tr('Profile')} />
          </div>
          {state.kind === 'gaggimate' && (
            <div className="chips">
              {MACHINE_MODES.map((m) => (
                <Chip key={m.mode} title={m.title} selected={(status.mode ?? 0) === m.mode} onClick={() => machine.setMode(m.mode)} />
              ))}
            </div>
          )}
          <div className="row">
            <span className="grow muted">{tr('Temperature')}</span>
            <button className="icon-btn filled" aria-label={tr('1 °C cooler')} onClick={() => machine.nudgeTemperature(false)}>
              <Minus size={18} />
            </button>
            <button className="icon-btn filled" aria-label={tr('1 °C hotter')} onClick={() => machine.nudgeTemperature(true)}>
              <Plus size={18} />
            </button>
          </div>
          {state.kind === 'gaggimate' && (
            <button className="btn tinted" onClick={() => machine.sendProfile(recipe, dose, temperature)}>
              <Send size={16} />{tr('Send recipe to machine')}
            </button>
          )}
          {state.notice && <div className="small muted">{state.notice}</div>}
          {status.systemMessage && (
            <div className="row small" style={{ color: 'var(--warn)', gap: 4 }}>
              <TriangleAlert size={14} />{status.systemMessage}
            </div>
          )}
        </>
      )}
    </Card>
  )
}

const httpsHint = () =>
  tr('Browsers block unencrypted connections to local devices from https pages. Open BrewCurve via localhost or http to connect to local hardware.')

function PressureRow() {
  const state = useStore(pressure.state)
  if (!state.enabled) return null
  return (
    <div className="row small">
      <Gauge size={16} className="accent" />
      <span className="grow">{tr('Pressure sensor')}</span>
      <span className="muted tnum">{pressure.isReady ? `${num1(state.pressure)} bar` : CONNECTION_LABELS[state.connection]}</span>
    </div>
  )
}

/** Settings: espresso machine and pressure sensor. */
export function EspressoSettings() {
  const state = useStore(machine.state)
  const sensor = useStore(pressure.state)
  const [host, setHost] = useState(state.host)

  const valid = gaggiMateUrl(host) != null
  const choose = (kind: MachineKind) => machine.configure(kind, valid ? host : state.host)

  return (
    <>
      <SectionHeader title={tr('Espresso machine')} />
      <Card>
        <div className="chips">
          <Chip title={tr('None')} selected={state.kind === 'none'} onClick={() => choose('none')} />
          <Chip title="GaggiMate" selected={state.kind === 'gaggimate'} onClick={() => choose('gaggimate')} />
          <Chip title="Decent DE1" selected={state.kind === 'decent'} onClick={() => choose('decent')} />
          <Chip title={tr('Demo machine')} selected={state.kind === 'demo'} onClick={() => choose('demo')} />
        </div>

        {state.kind === 'gaggimate' && (
          <>
            <label className="row">
              <span className="grow">{tr('Address')}</span>
              <input
                className="input"
                style={{ maxWidth: 200, textAlign: 'right' }}
                value={host}
                placeholder="gaggimate.local"
                autoCapitalize="none"
                autoCorrect="off"
                spellCheck={false}
                inputMode="url"
                onChange={(e) => setHost(e.target.value)}
                onBlur={() => {
                  if (valid && host !== state.host) machine.configure('gaggimate', host)
                }}
              />
            </label>
            {!valid && (
              <div className="small" style={{ color: 'var(--warn)' }}>
                {tr('Enter a host name like gaggimate.local or an IP address like 192.168.1.20.')}
              </div>
            )}
            {machineBlockedByHttps() && <div className="small" style={{ color: 'var(--warn)' }}>{httpsHint()}</div>}
          </>
        )}

        {state.kind === 'decent' && (
          <>
            <div className="small muted">
              {tr('Connect to your Decent DE1 over Web Bluetooth to read real-time pressure, flow, and temperature, and trigger auto-stop.')}
            </div>
            {bluetoothSupported() ? (
              <button
                className="btn tinted"
                style={{ marginTop: 8 }}
                onClick={() => void machine.decent.connect()}
                disabled={state.connection === 'connecting'}
              >
                {state.connection === 'connected' ? tr('Connected') : tr('Search for Decent DE1')}
              </button>
            ) : (
              <div className="small" style={{ color: 'var(--warn)' }}>
                {tr('Web Bluetooth is not supported in this browser. Use Chrome or Edge.')}
              </div>
            )}
          </>
        )}

        {state.kind !== 'none' && (
          <div className="row" style={{ marginTop: 8 }}>
            <span className="grow">{tr('Status')}</span>
            <span className="muted">
              {connectionText()}
              {state.connection === 'connected' && state.status.temperature != null
                ? ` · ${num1(state.status.temperature)} °C`
                : ''}
            </span>
          </div>
        )}
      </Card>

      <SectionHeader title={tr('Pressure sensor')} />
      <Card>
        <Toggle
          label="BOOKOO Espresso Monitor"
          checked={sensor.enabled}
          onChange={(v) => pressure.configure(v, sensor.isDemo)}
          detail={tr('Measures pressure at the group head. Works with any espresso machine.')}
        />
        {sensor.enabled && (
          <>
            <div className="row">
              <span className="grow">{sensor.isDemo ? tr('Demo sensor') : CONNECTION_LABELS[sensor.connection]}</span>
              {pressure.isReady && (
                <span className="muted tnum">
                  {num1(sensor.pressure)} bar{sensor.battery != null ? ` · ${sensor.battery}%` : ''}
                </span>
              )}
            </div>
            {!sensor.isDemo && bluetoothSupported() && sensor.connection !== 'connected' && (
              <button className="btn tinted" onClick={() => void pressure.connect()}>
                {tr('Connect sensor')}
              </button>
            )}
            {!sensor.isDemo && sensor.connection === 'connected' && (
              <button className="btn" onClick={() => void pressure.disconnect()}>
                {tr('Disconnect')}
              </button>
            )}
            {sensor.error && <div className="small" style={{ color: 'var(--warn)' }}>{sensor.error}</div>}
            <Toggle label={tr('Demo sensor')} checked={sensor.isDemo} onChange={(v) => pressure.configure(true, v)} detail={tr('Simulates the pressure of a shot.')} />
          </>
        )}
      </Card>
    </>
  )
}

/** Sheet to browse and pick profiles from the connected machine */
export function MachineProfilesSheet({ onClose }: { onClose: () => void }) {
  const state = useStore(machine.state)
  const [selectingId, setSelectingId] = useState<string | null>(null)

  useEffect(() => {
    machine.refreshProfiles()
  }, [])

  const choose = (p: MachineProfileSummary) => {
    setSelectingId(p.id)
    machine.selectProfile(p.id)
    if (p.recipe) {
      espressoSetup.select(p.recipe)
    }
    setTimeout(() => {
      setSelectingId(null)
      onClose()
    }, 250)
  }

  return (
    <Sheet onClose={onClose}>
      <div className="row">
        <span className="title grow" style={{ fontSize: 20 }}>
          {tr('Machine profiles')}
        </span>
        <button className="icon-btn" aria-label={tr('Refresh profiles')} onClick={() => machine.refreshProfiles()}>
          <RefreshCw size={18} />
        </button>
      </div>

      {state.connection !== 'connected' ? (
        <div className="row small" style={{ color: 'var(--warn)', margin: '12px 0' }}>
          <WifiOff size={18} />
          <span>{tr('The machine is not connected.')}</span>
        </div>
      ) : state.profilesLoading ? (
        <div className="small muted" style={{ textAlign: 'center', padding: 20 }}>
          {tr('Loading profiles…')}
        </div>
      ) : state.profiles.length === 0 ? (
        <div className="small muted" style={{ padding: 20 }}>
          {tr('No profiles found on the machine.')}
        </div>
      ) : (
        <div style={{ display: 'flex', flexDirection: 'column', gap: 6, margin: '12px 0' }}>
          {state.profiles.map((p) => {
            const isSelected = p.isSelected || selectingId === p.id
            return (
              <button
                key={p.id}
                className="row"
                onClick={() => choose(p)}
                style={{
                  background: isSelected ? 'var(--accent-soft)' : 'var(--fill)',
                  border: 'none',
                  borderRadius: 12,
                  padding: '10px 14px',
                  textAlign: 'left',
                  cursor: 'pointer',
                  color: 'inherit',
                }}
              >
                <span className="grow" style={{ fontWeight: isSelected ? 600 : 400 }}>
                  {p.label}
                </span>
                {p.isFavorite && <Star size={16} fill="var(--warn)" color="var(--warn)" />}
                {isSelected && <Check size={18} className="accent" />}
              </button>
            )
          })}
        </div>
      )}

      <div className="small muted">
        {tr('Selecting a profile sets it on the machine and uses its target yield, time, and pressure in BrewCurve.')}
      </div>
    </Sheet>
  )
}
