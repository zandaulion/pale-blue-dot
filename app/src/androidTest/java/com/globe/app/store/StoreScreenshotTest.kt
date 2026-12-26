package com.globe.app.store

import android.app.Activity
import android.app.LocaleManager
import android.content.Context
import android.graphics.Bitmap
import android.os.LocaleList
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.view.Window
import android.view.MotionEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.inspector.WindowInspector
import android.widget.TextView
import android.widget.ScrollView
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import androidx.test.platform.app.InstrumentationRegistry
import com.globe.app.GlobeSurfaceView
import com.globe.app.MainActivity
import com.globe.app.data.EarthRepository
import com.globe.app.eclipse.EclipseCatalog
import com.globe.app.eclipse.EclipseExplorer
import com.globe.app.eclipse.EclipseGeometry
import com.globe.app.events.EarthEventsProvider
import com.globe.app.places.PlaceStore
import com.globe.app.places.SavedPlace
import com.globe.app.wallpaper.WallpaperConfigActivity
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.Calendar
import java.util.TimeZone

/** Opt-in store captures. Seeds synthetic places and reports; restores preferences and locale. */
@RunWith(AndroidJUnit4::class)
class StoreScreenshotTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context get() = instrumentation.targetContext
    private fun field(activity: MainActivity, name: String) = MainActivity::class.java
        .getDeclaredField(name).apply { isAccessible = true }.get(activity)!!
    private fun globe(activity: MainActivity) = field(activity, "globeView") as GlobeSurfaceView
    private fun invoke(activity: MainActivity, name: String, vararg args: Any) {
        val types = args.map { when (it) {
            is Double -> Double::class.javaPrimitiveType!!
            is Long -> Long::class.javaPrimitiveType!!
            else -> it.javaClass
        } }.toTypedArray()
        MainActivity::class.java.getDeclaredMethod(name, *types).apply { isAccessible = true }.invoke(activity, *args)
    }
    private fun descendants(view: View): List<View> = listOf(view) +
        if (view is ViewGroup) (0 until view.childCount).flatMap { descendants(view.getChildAt(it)) } else emptyList()
    private fun taskLock(command: String) {
        instrumentation.uiAutomation.executeShellCommand("am task lock $command").use { descriptor ->
            android.os.ParcelFileDescriptor.AutoCloseInputStream(descriptor).use { it.readBytes() }
        }
    }
    private fun protect(activity: Activity) {
        val callback = activity.window.callback
        activity.window.callback = object : Window.Callback by callback {
            override fun dispatchTouchEvent(event: MotionEvent): Boolean = true
        }
    }
    private fun immersive(activity: Activity) {
        activity.window.insetsController?.hide(WindowInsets.Type.systemBars())
    }
    private fun settle() { instrumentation.waitForIdleSync(); Thread.sleep(1400) }
    /** Android's screen-pinning hint ("To unpin this app…"), raised by stray touches on the navigation area. */
    private fun pinHintShown(): Boolean = instrumentation.uiAutomation.windows.any { window ->
        window.root?.findAccessibilityNodeInfosByText("unpin")?.isNotEmpty() == true
    }
    private fun dialogShown(): Boolean {
        var shown = false
        instrumentation.runOnMainSync { shown = WindowInspector.getGlobalWindowViews().size > 1 }
        return shown
    }
    /**
     * Capture, retrying while a system hint covers the screen or (for [dialog] shots) the dialog
     * has been dismissed; [prepare] re-creates the scene before each attempt.
     */
    private fun capture(activity: Activity, directory: File, name: String, dialog: Boolean = false, prepare: (() -> Unit)? = null) {
        repeat(6) { attempt ->
            prepare?.let { instrumentation.runOnMainSync(it) }
            captureOnce(activity, directory, name, dialog)
            if (!pinHintShown() && (!dialog || dialogShown())) return
            Thread.sleep(2500)
            if (attempt == 5) error("Could not capture $name without a system hint or with its dialog")
        }
    }
    private fun captureOnce(activity: Activity, directory: File, name: String, dialog: Boolean) {
        instrumentation.runOnMainSync {
            immersive(activity)
            if (dialog) WindowInspector.getGlobalWindowViews().forEach {
                it.windowInsetsController?.hide(WindowInsets.Type.systemBars())
            }
        }
        settle()
        // Android's first-use immersive hint owns focus until its explicit acknowledgement.
        val root = instrumentation.uiAutomation.rootInActiveWindow
        if (root?.packageName?.toString() == "com.android.systemui" &&
            root.findAccessibilityNodeInfosByText("Viewing full screen").isNotEmpty()) {
            val button = root.findAccessibilityNodeInfosByText("Got it").single()
            check(button.performAction(AccessibilityNodeInfo.ACTION_CLICK))
            settle()
        }
        val diagnostic = requireNotNull(instrumentation.uiAutomation.takeScreenshot())
        File(directory, "$name.png").outputStream().use { diagnostic.compress(Bitmap.CompressFormat.PNG, 100, it) }
        diagnostic.recycle()
        instrumentation.runOnMainSync {
            val windows = if (dialog) WindowInspector.getGlobalWindowViews() else listOf(activity.window.decorView)
            check(windows.any { it.hasWindowFocus() }) { "App lost focus: $name" }
            windows.flatMap(::descendants).filterIsInstance<TextView>()
                .filter { it.isShown && it.text.isNotEmpty() }.forEach { view ->
                    val layout = view.layout ?: return@forEach
                    check(layout.height <= view.height - view.compoundPaddingTop - view.compoundPaddingBottom + 2) {
                        "Clipped text height in $name: ${view.text}"
                    }
                    for (line in 0 until layout.lineCount) {
                        check(layout.getLineMax(line) <= layout.width + 2) { "Clipped text width in $name" }
                        check(layout.getEllipsisCount(line) == 0) { "Truncated text in $name" }
                    }
                }
        }
        val bitmap = requireNotNull(instrumentation.uiAutomation.takeScreenshot())
        File(directory, "$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        bitmap.recycle()
    }
    private fun date(year: Int, month: Int, day: Int) = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
        clear(); set(year, month, day, 12, 0)
    }.timeInMillis
    private fun restorePreferences(name: String, values: Map<String, *>) {
        val editor = context.getSharedPreferences(name, Context.MODE_PRIVATE).edit().clear()
        values.forEach { (key, value) -> when (value) {
            is Boolean -> editor.putBoolean(key, value)
            is Float -> editor.putFloat(key, value)
            is Int -> editor.putInt(key, value)
            is Long -> editor.putLong(key, value)
            is String -> editor.putString(key, value)
            is Set<*> -> editor.putStringSet(key, value.filterIsInstance<String>().toSet())
        } }
        check(editor.commit())
    }
    @SdkSuppress(minSdkVersion = 33)
    @Test fun captureStoreScreens() {
        if (InstrumentationRegistry.getArguments().getString("storeScreenshots") != "true") return
        val profile = requireNotNull(InstrumentationRegistry.getArguments().getString("storeProfile"))
        require(profile in listOf("phone", "tablet-7", "tablet-10", "fold-square", "fold-43", "fold-outer"))
        // A folded foldable's outer screen is phone-shaped; frame it like the phone.
        val narrow = profile == "phone" || profile == "fold-outer"
        val directory = File(context.getExternalFilesDir(null), "store-screenshots/$profile").apply { mkdirs() }
        val names = File(context.applicationInfo.dataDir, "shared_prefs").listFiles().orEmpty()
            .filter { it.extension == "xml" }.map { it.nameWithoutExtension }.toSet() +
            setOf("globe_prefs", "saved_places", "discoveries", "field_notebook_v1", "wallpaper_prefs")
        val preferences = names.associateWith { context.getSharedPreferences(it, Context.MODE_PRIVATE).all }
        val localeManager = context.getSystemService(LocaleManager::class.java)
        val originalLocale = localeManager.applicationLocales
        val originalTimeZone = TimeZone.getDefault()
        try {
            // Deliberately fixed display timezone; never expose a device/user timezone preference.
            TimeZone.setDefault(TimeZone.getTimeZone("UTC"))
            names.forEach { restorePreferences(it, emptyMap<String, Any>()) }
            context.getSharedPreferences("globe_prefs", Context.MODE_PRIVATE).edit()
                .putBoolean("onboarded", true).putBoolean("narrate_enabled", false).putBoolean("device_narrate_enabled", false)
                .putBoolean("music_enabled", false).putBoolean("reduce_motion", true)
                .putBoolean("layer_aurora", false).commit()
            // Explicitly fictional place; never reuse a person's saved places or coordinates.
            PlaceStore(context).save(SavedPlace("synthetic-place", "Sample place", 20.0, -15.0, "Etc/UTC"))
            instrumentation.runOnMainSync { localeManager.applicationLocales = LocaleList.forLanguageTags("en-US") }
            ActivityScenario.launch(MainActivity::class.java).use { scenario ->
                lateinit var activity: MainActivity
                scenario.onActivity { activity = it; immersive(it); protect(it) }
                taskLock(activity.taskId.toString())
                try {
                    settle()
                    Thread.sleep(6000) // Let Android's task-pinning toast disappear before the first capture.
                    scenario.onActivity {
                        val repository = field(it, "repository") as EarthRepository
                        @Suppress("UNCHECKED_CAST")
                        val observer = field(it, "repositoryObserver") as (EarthRepository.Snapshot) -> Unit
                        repository.removeObserver(observer)
                        (field(it, "onboardingOverlay") as View).visibility = View.GONE
                        val view = globe(it)
                        view.camera.reduceMotion = true
                        view.camera.restore(-65f, 20f, if (narrow) 8.5f else 5.4f)
                        view.renderer.setAllEvents(emptyList())
                        view.renderer.setPlaces(emptyList())
                        view.sceneClock.exit()
                        invoke(it, "updateTimeLabel")
                    }
                    // Total solar eclipse of 2 August 2027, seen from Luxor at its maximum there.
                    val luxor = 25.6872 to 32.6396
                    val eclipse = EclipseCatalog.all { context.assets.open(EclipseCatalog.ASSET) }
                        .single { it.kind == EclipseCatalog.Kind.SOLAR && it.greatestMs in date(2027, Calendar.AUGUST, 1)..date(2027, Calendar.AUGUST, 3) }
                    val maximum = requireNotNull(EclipseGeometry.localSolar(eclipse.greatestMs - 3 * 3_600_000L,
                        eclipse.greatestMs + 3 * 3_600_000L, luxor.first, luxor.second).maximum)
                    lateinit var explorer: EclipseExplorer
                    scenario.onActivity {
                        explorer = field(it, "eclipseExplorer") as EclipseExplorer
                        explorer.enter(eclipse, listOf(eclipse), { luxor })
                        // Luxor is not in the offline city catalog; name the pin for the caption it illustrates.
                        EclipseExplorer::class.java.getDeclaredField("placeName").apply { isAccessible = true }.set(explorer, "Luxor")
                        globe(it).sceneClock.seek(maximum)
                    }
                    Thread.sleep(3000) // Path of totality and Luxor's local circumstances are computed in the background.
                    capture(activity, directory, "01-eclipse-sky")
                    scenario.onActivity {
                        EclipseExplorer::class.java.getDeclaredMethod("setSky", Boolean::class.javaPrimitiveType)
                            .apply { isAccessible = true }.invoke(explorer, false)
                    }
                    Thread.sleep(2000)
                    capture(activity, directory, "02-eclipse-path")
                    scenario.onActivity {
                        explorer.exit()
                        val view = globe(it)
                        view.camera.restore(-65f, 20f, if (narrow) 8.5f else 5.4f)
                        view.sceneClock.exit()
                        invoke(it, "updateTimeLabel")
                    }
                    capture(activity, directory, "03-real-time-earth")
                    // Fictional event, clearly labelled in its actual native information card.
                    val now = System.currentTimeMillis()
                    val event = EarthEventsProvider.Event("synthetic-earthquake", 20.0, -15.0,
                        "Example earthquake", EarthEventsProvider.Event.Type.EARTHQUAKE,
                        now, null, "Sample data · illustration", null, 5.2f, 18f, emptyList(), 0.014f)
                    lateinit var main: MainActivity
                    scenario.onActivity { main = it }
                    capture(activity, directory, "04-earth-events", dialog = true) {
                        // Runs on the main thread: look at the windows directly.
                        if (WindowInspector.getGlobalWindowViews().size <= 1) invoke(main, "showEventCard", event)
                    }
                    instrumentation.sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
                    settle()
                    scenario.onActivity {
                        invoke(it, "hideEventCard")
                        invoke(it, "enterExploreTime", date(2026, Calendar.JUNE, 21))
                        // Show the explanatory diagram and hemisphere examples on shorter tablet windows.
                        if (!narrow) (field(it, "companionScroll") as ScrollView).post {
                            (field(it, "companionScroll") as ScrollView).fullScroll(View.FOCUS_DOWN)
                        }
                    }
                    capture(activity, directory, "05-seasons")
                    scenario.onActivity {
                        invoke(it, "closeCompanionPanel")
                        val view = globe(it)
                        view.sceneClock.exit()
                        view.camera.restore(-65f, 20f, if (narrow) 8.5f else 5.4f)
                        invoke(it, "updateTimeLabel")
                        invoke(it, "showCompanionPanel", "Settings")
                    }
                    capture(activity, directory, "06-languages-and-narration")
                    scenario.onActivity { invoke(it, "showCompanionPanel", "Today") }
                    capture(activity, directory, "08-today")
                } finally { taskLock("stop") }
            }
            // App preview, rather than a fabricated launcher/widget montage.
            ActivityScenario.launch(WallpaperConfigActivity::class.java).use { scenario ->
                lateinit var activity: WallpaperConfigActivity
                scenario.onActivity { activity = it; immersive(it); protect(it) }
                taskLock(activity.taskId.toString())
                try {
                    Thread.sleep(10000) // Let Android's task-pinning toast disappear before capture.
                    capture(activity, directory, "07-live-wallpaper")
                } finally { taskLock("stop") }
            }
        } finally {
            TimeZone.setDefault(originalTimeZone)
            preferences.forEach { (name, values) -> restorePreferences(name, values) }
            instrumentation.runOnMainSync { localeManager.applicationLocales = originalLocale }
        }
    }

    private fun shell(command: String) {
        instrumentation.uiAutomation.executeShellCommand(command).use { descriptor ->
            android.os.ParcelFileDescriptor.AutoCloseInputStream(descriptor).use { it.readBytes() }
        }
    }

    /**
     * Opt-in screen recording of the total solar eclipse of 2 August 2027 seen from Luxor, for the website.
     * Plays from 75 minutes before Luxor's maximum to 70 minutes after it in Sky view, on Auto speed, and
     * records the screen to /data/local/tmp/pbd-luxor-eclipse.mp4 (pull it, then delete it).
     */
    @SdkSuppress(minSdkVersion = 33)
    @Test fun recordLuxorEclipse() {
        if (InstrumentationRegistry.getArguments().getString("storeVideo") != "true") return
        val output = "/data/local/tmp/pbd-luxor-eclipse.mp4"
        // Optional recording size, e.g. 1920x1080 for a landscape tablet profile; the device default otherwise.
        val size = InstrumentationRegistry.getArguments().getString("videoSize")
            ?.also { require(Regex("\\d+x\\d+").matches(it)) }?.let { "--size $it " }.orEmpty()
        val names = File(context.applicationInfo.dataDir, "shared_prefs").listFiles().orEmpty()
            .filter { it.extension == "xml" }.map { it.nameWithoutExtension }.toSet() +
            setOf("globe_prefs", "saved_places", "discoveries", "field_notebook_v1", "wallpaper_prefs")
        val preferences = names.associateWith { context.getSharedPreferences(it, Context.MODE_PRIVATE).all }
        val localeManager = context.getSystemService(LocaleManager::class.java)
        val originalLocale = localeManager.applicationLocales
        val originalTimeZone = TimeZone.getDefault()
        try {
            TimeZone.setDefault(TimeZone.getTimeZone("UTC"))
            names.forEach { restorePreferences(it, emptyMap<String, Any>()) }
            context.getSharedPreferences("globe_prefs", Context.MODE_PRIVATE).edit()
                .putBoolean("onboarded", true).putBoolean("narrate_enabled", false).putBoolean("device_narrate_enabled", false)
                .putBoolean("music_enabled", false).putBoolean("reduce_motion", true)
                .putBoolean("layer_aurora", false).commit()
            instrumentation.runOnMainSync { localeManager.applicationLocales = LocaleList.forLanguageTags("en-US") }
            ActivityScenario.launch(MainActivity::class.java).use { scenario ->
                lateinit var activity: MainActivity
                scenario.onActivity { activity = it; immersive(it); protect(it) }
                taskLock(activity.taskId.toString())
                try {
                    settle()
                    Thread.sleep(6000) // Let Android's task-pinning toast disappear before recording.
                    val luxor = 25.6872 to 32.6396
                    val eclipse = EclipseCatalog.all { context.assets.open(EclipseCatalog.ASSET) }
                        .single { it.kind == EclipseCatalog.Kind.SOLAR && it.greatestMs in date(2027, Calendar.AUGUST, 1)..date(2027, Calendar.AUGUST, 3) }
                    val maximum = requireNotNull(EclipseGeometry.localSolar(eclipse.greatestMs - 3 * 3_600_000L,
                        eclipse.greatestMs + 3 * 3_600_000L, luxor.first, luxor.second).maximum)
                    val start = maximum - 75 * 60_000L
                    val end = maximum + 70 * 60_000L
                    lateinit var explorer: EclipseExplorer
                    scenario.onActivity {
                        val repository = field(it, "repository") as EarthRepository
                        @Suppress("UNCHECKED_CAST")
                        val observer = field(it, "repositoryObserver") as (EarthRepository.Snapshot) -> Unit
                        repository.removeObserver(observer)
                        (field(it, "onboardingOverlay") as View).visibility = View.GONE
                        val view = globe(it)
                        view.camera.reduceMotion = true
                        view.renderer.setAllEvents(emptyList())
                        view.renderer.setPlaces(emptyList())
                        explorer = field(it, "eclipseExplorer") as EclipseExplorer
                        explorer.enter(eclipse, listOf(eclipse), { luxor })
                        EclipseExplorer::class.java.getDeclaredField("placeName").apply { isAccessible = true }.set(explorer, "Luxor")
                        view.sceneClock.setPlaying(false)
                        view.sceneClock.seek(start)
                    }
                    Thread.sleep(4000) // Path of totality and Luxor's local circumstances are computed in the background.
                    val toggle = EclipseExplorer::class.java.getDeclaredMethod("togglePlay").apply { isAccessible = true }
                    instrumentation.uiAutomation.executeShellCommand("screenrecord ${size}--bit-rate 16000000 --time-limit 170 $output").use { recording ->
                        Thread.sleep(1500)
                        scenario.onActivity { toggle.invoke(explorer) }
                        val deadline = System.currentTimeMillis() + 150_000L
                        var now = start
                        while (now < end && System.currentTimeMillis() < deadline) {
                            Thread.sleep(100)
                            scenario.onActivity { now = globe(it).sceneClock.nowMs() }
                        }
                        scenario.onActivity { if (globe(it).sceneClock.isPlaying) toggle.invoke(explorer) }
                        Thread.sleep(1500)
                        shell("pkill -INT screenrecord")
                        Thread.sleep(1500) // screenrecord finishes the MP4 after the interrupt.
                    }
                    scenario.onActivity {
                        explorer.exit()
                        globe(it).sceneClock.exit()
                    }
                } finally { taskLock("stop") }
            }
        } finally {
            TimeZone.setDefault(originalTimeZone)
            preferences.forEach { (name, values) -> restorePreferences(name, values) }
            instrumentation.runOnMainSync { localeManager.applicationLocales = originalLocale }
        }
    }
}
