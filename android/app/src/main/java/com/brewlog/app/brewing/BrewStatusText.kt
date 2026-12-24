package com.brewlog.app.brewing

import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.grams1
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.tr

/** Before the timer runs: nothing to count yet, only something to do. */
val BrewPhase.isPreparing: Boolean
    get() = this == BrewPhase.RINSING || this == BrewPhase.DOSING || this == BrewPhase.PREPARING

/** What to do now, before the pour. */
fun prepareTitle(phase: BrewPhase, espresso: Boolean, followsMachine: Boolean, scaleReady: Boolean): String = when (phase) {
    BrewPhase.RINSING -> tr("Rinse the paper")
    BrewPhase.DOSING -> if (espresso) tr("Weigh the beans") else tr("Pour in the beans")
    BrewPhase.PREPARING -> when {
        espresso -> tr("Lock in the portafilter, cup on the scale")
        scaleReady -> tr("Put it on the scale")
        else -> tr("Add the coffee")
    }
    else -> when {
        espresso -> if (followsMachine) tr("Start the shot") else tr("Ready for the shot")
        scaleReady -> tr("Start pouring")
        else -> tr("Ready when you are")
    }
}

/** The line in the notification: the step and the weight while brewing, before that what to do and with which brewer. */
fun notificationText(recipe: Recipe, snapshot: BrewSnapshot, title: String, brewer: String?, dose: Double): String {
    if (snapshot.phase == BrewPhase.BREWING) {
        val step = snapshot.currentStepIndex?.let { recipe.steps.getOrNull(it) }?.headline ?: tr("Brewing")
        return if (snapshot.usesScale) "$step · ${maxOf(snapshot.weight, 0.0).toInt()} g" else step
    }
    val detail = when (snapshot.phase) {
        BrewPhase.DOSING -> tr("{weight} of {dose}", "weight" to num1(maxOf(snapshot.weight, 0.0)), "dose" to dose.grams1())
        BrewPhase.ARMED -> recipe.steps.firstOrNull()?.headline
        else -> brewer
    }
    return listOfNotNull(title, detail).joinToString(" · ")
}
