package com.brewlog.app.domain

import kotlinx.serialization.Serializable

/** A brew in "Recently deleted". [putBack]: its coffee went back into the bag. */
@Serializable
data class DeletedBrew(val brew: Brew, val deletedAt: Long, val putBack: Boolean = false) {
    fun daysLeft(now: Long): Int = ((deletedAt + Trash.DAYS * Trash.DAY - now + Trash.DAY - 1) / Trash.DAY).toInt().coerceAtLeast(0)
}

/** Deleted brews stay for 30 days. Mirrors BrewCurve/Models/BrewTrash.swift and web/src/domain/trash.ts. */
object Trash {
    const val DAYS = 30
    internal const val DAY = 86_400_000L

    private fun AppData.moveDose(beanId: String?, grams: Double) =
        beans.map { if (it.id == beanId) it.copy(remaining = (it.remaining + grams).coerceAtLeast(0.0)) else it }

    /** [putBack]: the brew never counted (discarded), so its coffee goes back into the bag until it is restored. */
    fun delete(data: AppData, id: String, putBack: Boolean, now: Long): AppData {
        val brew = data.brews.firstOrNull { it.id == id } ?: return data
        return data.copy(
            brews = data.brews.filterNot { it.id == id },
            beans = if (putBack) data.moveDose(brew.beanId, brew.dose) else data.beans,
            deletedBrews = listOf(DeletedBrew(brew, now, putBack)) + data.deletedBrews.filterNot { it.brew.id == id },
        )
    }

    fun restore(data: AppData, id: String): AppData {
        val entry = data.deletedBrews.firstOrNull { it.brew.id == id } ?: return data
        val brew = entry.brew
        return data.copy(
            brews = if (data.brews.any { it.id == id }) data.brews
                else data.brews + brew.copy(beanId = brew.beanId?.takeIf { bean -> data.beans.any { it.id == bean } }),
            beans = if (entry.putBack) data.moveDose(brew.beanId, -brew.dose) else data.beans,
            deletedBrews = data.deletedBrews.filterNot { it.brew.id == id },
        )
    }

    fun expired(data: AppData, now: Long): List<String> = data.deletedBrews.filter { now - it.deletedAt >= DAYS * DAY }.map { it.brew.id }
}
