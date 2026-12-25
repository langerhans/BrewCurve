package com.brewlog.app.domain

import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset

/** Material's date picker thinks in days that start at midnight UTC; the app in moments on this phone's clock. */
object PickerDate {
    /** The day of a moment, for the picker. */
    fun toPicker(millis: Long, zone: ZoneId = ZoneId.systemDefault()): Long =
        Instant.ofEpochMilli(millis).atZone(zone).toLocalDate().atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()

    /** The picked day at the time of day of [keepTimeOf], on this phone's clock. */
    fun fromPicker(picked: Long, keepTimeOf: Long, zone: ZoneId = ZoneId.systemDefault()): Long {
        val day = Instant.ofEpochMilli(picked).atZone(ZoneOffset.UTC).toLocalDate()
        return day.atTime(Instant.ofEpochMilli(keepTimeOf).atZone(zone).toLocalTime()).atZone(zone).toInstant().toEpochMilli()
    }
}
