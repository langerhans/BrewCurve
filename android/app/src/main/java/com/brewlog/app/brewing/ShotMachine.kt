package com.brewlog.app.brewing

import com.brewlog.app.domain.Recipe
import com.brewlog.app.machine.MachineKind
import com.brewlog.app.machine.MachineStatus

/** What the brew engine needs from an espresso machine. */
interface ShotMachine {
    val kind: MachineKind
    val isConnected: Boolean
    /** BrewCurve can start and stop shots on this machine. */
    val canControl: Boolean
    val readsPressure: Boolean
    val status: MachineStatus
    fun prepareForShot(recipe: Recipe)
    fun cancelShot()
    fun startShot(ignoreWarnings: Boolean = false)
    fun stopShot()
    fun tareScale()
    /** The pump started (true) or stopped (false). */
    fun onShot(listener: (Boolean, Long) -> Unit): () -> Unit
    /** The connection was lost during a shot: the pump may well be running on. */
    fun onConnectionLost(listener: (Long) -> Unit): () -> Unit
    fun onReading(listener: (MachineStatus, Long) -> Unit): () -> Unit
}
