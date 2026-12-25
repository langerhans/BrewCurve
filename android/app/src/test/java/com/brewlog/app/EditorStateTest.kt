package com.brewlog.app

import androidx.compose.runtime.saveable.SaverScope
import androidx.compose.runtime.toMutableStateList
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.Equipment
import com.brewlog.app.domain.EquipmentType
import com.brewlog.app.domain.GrinderSpec
import com.brewlog.app.domain.PourStyle
import com.brewlog.app.domain.RecipeStep
import com.brewlog.app.domain.StepKind
import com.brewlog.app.domain.ValveState
import com.brewlog.app.tools.PhotoDrafts
import com.brewlog.app.ui.screens.EditableStep
import com.brewlog.app.ui.screens.Opened
import com.brewlog.app.ui.screens.mergeEdits
import com.brewlog.app.ui.screens.openedSaver
import com.brewlog.app.ui.screens.stepsSaver
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.ObjectInputStream
import java.io.ObjectOutputStream
import java.io.Serializable

/** What the editors keep when Android rebuilds the screen (folding, dark mode, app closed in the background). */
class EditorStateTest {
    @get:Rule val folder = TemporaryFolder()

    /** Saved and written out like the system does it when it closes the app. */
    private fun rebuilt(steps: List<EditableStep>): List<EditableStep> {
        val saved = with(stepsSaver) { SaverScope { true }.save(steps.toMutableStateList()) } as Serializable
        val bytes = ByteArrayOutputStream().also { out -> ObjectOutputStream(out).use { it.writeObject(saved) } }.toByteArray()
        return stepsSaver.restore(ObjectInputStream(ByteArrayInputStream(bytes)).readObject())!!
    }

    @Test fun recipeStepsComeBackAsTheyWereEdited() {
        val steps = listOf(
            RecipeStep(StepKind.BLOOM, 0.0, 45.0, ValveState.CLOSED, "slowly", pour = PourStyle.STRAIGHT),
            RecipeStep(StepKind.POUR, 30.0, 150.0),
            RecipeStep(StepKind.SWIRL, 60.0),
        ).map(::EditableStep)
        assertEquals(steps.map { it.toStep() }, rebuilt(steps).map { it.toStep() })
    }

    @Test fun deletedStepsStayDeleted() {
        assertEquals(0, rebuilt(emptyList()).size)
    }

    /** The bean's editor was still open in its tab while a brew used some of the beans. */
    @Test fun anOldDraftOnlySavesWhatWasEdited() {
        val opened = Bean(id = "b", name = "Yirga", remaining = 250.0, notes = "fruity")
        val current = opened.copy(remaining = 232.0, isArchived = true)
        assertEquals(current.copy(name = "Yirgacheffe", notes = ""), mergeEdits(opened, opened.copy(name = "Yirgacheffe", notes = ""), current))
        // Typed in the editor: that counts.
        assertEquals(100.0, mergeEdits(opened, opened.copy(remaining = 100.0), current).remaining, 0.0)
        assertEquals(null, mergeEdits(opened.copy(price = 12.0), opened.copy(price = null), current.copy(price = 12.0)).price)

        val grinder = Equipment(id = "g", name = "ZP6", type = EquipmentType.GRINDER)
        val calibrated = grinder.copy(grinder = grinder.grinder.copy(micronsPerStep = 22.0))
        val renamed = grinder.copy(grinder = grinder.grinder.copy(rangeNote = "0-60"))
        assertEquals(GrinderSpec(rangeNote = "0-60", micronsPerStep = 22.0), mergeEdits(grinder, renamed, calibrated).grinder)
        // New, or deleted in the meantime: as it was edited.
        assertEquals(opened, mergeEdits(null, opened, null))
    }

    @Test fun theOpenedRecordComesBack() {
        val saver = openedSaver(Bean.serializer())
        fun rebuilt(bean: Bean?) = saver.restore(with(saver) { SaverScope { true }.save(Opened(bean)) }!!)!!.record
        val bean = Bean(name = "Yirga", price = 12.5)
        assertEquals(bean, rebuilt(bean))
        assertNull(rebuilt(null))
    }

    @Test fun aStepThatIsNotAPourAtTheMomentKeepsItsTarget() {
        val step = EditableStep(RecipeStep(StepKind.POUR, 30.0, 150.0)).apply { kind = StepKind.SWIRL }
        val back = rebuilt(listOf(step)).single()
        back.kind = StepKind.POUR
        assertEquals(150.0, back.target!!, 0.0)
    }

    @Test fun aPickedPhotoComesBackFromItsDraft() {
        val drafts = PhotoDrafts(folder.root)
        val first = drafts.replace(null, byteArrayOf(1))
        val second = drafts.replace(first, byteArrayOf(2))
        assertArrayEquals(byteArrayOf(2), drafts.restore(second, stored = byteArrayOf(9)))
        assertEquals(1, folder.root.list()!!.size)
        // Removed: also after the screen is rebuilt.
        assertNull(drafts.restore(drafts.replace(second, null), stored = byteArrayOf(9)))
        assertTrue(folder.root.list()!!.isEmpty())
    }

    @Test fun aClearedCacheFallsBackToTheStoredPhoto() {
        val drafts = PhotoDrafts(folder.root)
        val name = drafts.replace(null, byteArrayOf(1))
        folder.root.listFiles()!!.forEach { it.delete() }
        assertArrayEquals(byteArrayOf(9), drafts.restore(name, stored = byteArrayOf(9)))
    }

    @Test fun onlyOldDraftsOfOtherEditorsAreCleanedUp() {
        val drafts = PhotoDrafts(folder.root)
        val recent = drafts.replace(null, byteArrayOf(1))!!
        val old = drafts.replace(null, byteArrayOf(2))!!
        folder.root.resolve(old).setLastModified(System.currentTimeMillis() - 8L * 24 * 60 * 60 * 1000)
        folder.newFile("bag.jpg")
        val new = drafts.replace(null, byteArrayOf(3))!!
        assertEquals(setOf(recent, new, "bag.jpg"), folder.root.list()!!.toSet())
    }
}
