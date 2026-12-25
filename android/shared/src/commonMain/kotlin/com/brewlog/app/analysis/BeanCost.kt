package com.brewlog.app.analysis

import com.brewlog.app.domain.Bean

/** What the coffee in a cup costs, from the price of the bag. Same rules as `BeanCost` on iOS. */
object BeanCost {
    /** Until the beans were brewed once. */
    const val USUAL_DOSE = 15.0

    /** Null without a price, a bag weight or a dose. */
    fun of(dose: Double, price: Double?, bagWeight: Double): Double? =
        if (price != null && price > 0 && bagWeight > 0 && dose > 0) price * dose / bagWeight else null

    fun of(dose: Double, bean: Bean?): Double? = bean?.let { of(dose, it.price, it.bagWeight) }
}
