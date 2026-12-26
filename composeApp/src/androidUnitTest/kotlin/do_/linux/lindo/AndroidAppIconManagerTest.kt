package do_.linux.lindo

import do_.linux.lindo.ui.LinDoAppIcon
import do_.linux.lindo.ui.LinDoIconArtwork
import do_.linux.lindo.ui.LinDoIconBackground
import do_.linux.lindo.ui.launcherIconComponentClassName
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class AndroidAppIconManagerTest {
    private val linAuto = LinDoAppIcon.Default
    private val happyDark = LinDoAppIcon(LinDoIconArtwork.Happy, LinDoIconBackground.Black)
    private val happySystem = LinDoAppIcon(LinDoIconArtwork.Happy, LinDoIconBackground.System)

    @Test
    fun upgradeWithCustomIconLaunchedViaNewDefaultAliasPreservesCustomIconAndDefersReconcile() {
        // User had explicitly selected HappyDark before upgrading to v4 where LinAuto became android:enabled="true".
        // Launcher now sees both LinAuto (DEFAULT) and HappyDark (ENABLED); user taps the new LinAuto alias.
        val enabled = listOf(linAuto, happyDark)
        val explicitlyEnabled = listOf(happyDark)
        val launchAlias = launcherIconComponentClassName(linAuto)

        val selected = chooseRestoredLauncherIcon(
            enabled = enabled,
            explicitlyEnabled = explicitlyEnabled,
            launchComponent = launchAlias,
            componentOf = ::launcherIconComponentClassName
        )
        assertEquals(happyDark, selected)
        assertTrue(
            shouldDeferLauncherIconReconcile(
                enabled = enabled,
                selected = selected,
                launchComponent = launchAlias,
                componentOf = ::launcherIconComponentClassName
            ),
            "Disabling the active LinAuto launch alias in onCreate must be deferred to onStop()"
        )
    }

    @Test
    fun upgradeFromUntouchedV3DefaultMigratesToLinAuto() {
        // Untouched v3 install: HappySystem is now manifest-disabled, LinAuto is manifest-enabled (DEFAULT).
        val enabled = listOf(linAuto)
        val explicitlyEnabled = emptyList<LinDoAppIcon>()
        val launchAlias = launcherIconComponentClassName(linAuto)

        val selected = chooseRestoredLauncherIcon(
            enabled = enabled,
            explicitlyEnabled = explicitlyEnabled,
            launchComponent = launchAlias,
            componentOf = ::launcherIconComponentClassName
        )
        assertEquals(linAuto, selected)
        assertFalse(
            shouldDeferLauncherIconReconcile(
                enabled = enabled,
                selected = selected,
                launchComponent = launchAlias,
                componentOf = ::launcherIconComponentClassName
            )
        )
    }

    @Test
    fun postUpgradeRevertToLegacyIconIsPreserved() {
        val enabled = listOf(happySystem)
        val explicitlyEnabled = listOf(happySystem)
        val launchAlias = launcherIconComponentClassName(happySystem)

        val selected = chooseRestoredLauncherIcon(
            enabled = enabled,
            explicitlyEnabled = explicitlyEnabled,
            launchComponent = launchAlias,
            componentOf = ::launcherIconComponentClassName
        )
        assertEquals(happySystem, selected)
        assertFalse(
            shouldDeferLauncherIconReconcile(
                enabled = enabled,
                selected = selected,
                launchComponent = launchAlias,
                componentOf = ::launcherIconComponentClassName
            )
        )
    }

    @Test
    fun duplicateAliasesLaunchedViaSelectedAliasDoesNotNeedDeferral() {
        val enabled = listOf(linAuto, happyDark)
        val explicitlyEnabled = listOf(happyDark)
        val launchAlias = launcherIconComponentClassName(happyDark)

        val selected = chooseRestoredLauncherIcon(
            enabled = enabled,
            explicitlyEnabled = explicitlyEnabled,
            launchComponent = launchAlias,
            componentOf = ::launcherIconComponentClassName
        )
        assertEquals(happyDark, selected)
        assertFalse(
            shouldDeferLauncherIconReconcile(
                enabled = enabled,
                selected = selected,
                launchComponent = launchAlias,
                componentOf = ::launcherIconComponentClassName
            )
        )
    }
}
