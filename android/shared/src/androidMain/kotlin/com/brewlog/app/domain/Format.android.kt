package com.brewlog.app.domain

import java.text.DateFormat
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.Date
import java.util.Locale
import java.util.UUID

actual fun fmt0(value: Double): String = String.format(Locale.US, "%.0f", value)

actual fun fmt1(value: Double): String = String.format(Locale.US, "%.1f", value)

actual fun fmtDecimals(value: Double, decimals: Int): String = String.format(Locale.US, "%.${decimals}f", value)

actual fun newId(): String = UUID.randomUUID().toString()

/** For dates and the voice: the language of the app, the region of the device. */
fun appLocale(): Locale = Locale.Builder().setLanguage(Lang.language).setRegion(Locale.getDefault().country).build()

actual fun formatDate(millis: Long, withTime: Boolean): String {
    val format = if (withTime) {
        DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT, appLocale())
    } else {
        DateFormat.getDateInstance(DateFormat.MEDIUM, appLocale())
    }
    return format.format(Date(millis))
}

actual fun calendarDays(from: Long, to: Long): Int {
    val zone = ZoneId.systemDefault()
    return ChronoUnit.DAYS.between(Instant.ofEpochMilli(from).atZone(zone).toLocalDate(), Instant.ofEpochMilli(to).atZone(zone).toLocalDate()).toInt()
}

actual fun currentTimeMillis(): Long = System.currentTimeMillis()

/** A price in the currency of the device's region ("€0.90", "0,90 €"); just the number when the region is unknown. */
fun money(value: Double, locale: Locale = appLocale()): String =
    if (locale.country.isEmpty()) num(fmtDecimals(value, 2)) else java.text.NumberFormat.getCurrencyInstance(locale).format(value)

/** "€", or nothing when the region is unknown. */
fun currencySymbol(locale: Locale = appLocale()): String =
    if (locale.country.isEmpty()) "" else java.util.Currency.getInstance(locale)?.getSymbol(locale).orEmpty()
