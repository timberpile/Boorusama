package com.timberpile.boorusama

import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class AndroidAppRuntimeTest {
    @Test
    fun workerEngineSurvivesActivityAttachRecreationAndClose() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        lateinit var engine: FlutterEngine
        instrumentation.runOnMainSync {
            engine = AndroidAppRuntime.get(instrumentation.targetContext).engine
        }

        ActivityScenario.launch(MainActivity::class.java).use { activity ->
            activity.onActivity {
                val fragment = it.supportFragmentManager.fragments
                    .filterIsInstance<FlutterFragment>().single()
                assertSame(engine, fragment.flutterEngine)
            }
            activity.recreate()
            activity.onActivity {
                val fragment = it.supportFragmentManager.fragments
                    .filterIsInstance<FlutterFragment>().single()
                assertSame(engine, fragment.flutterEngine)
                assertTrue(engine.dartExecutor.isExecutingDart)
            }
        }

        instrumentation.runOnMainSync {
            assertSame(engine, AndroidAppRuntime.get(instrumentation.targetContext).engine)
            assertSame(engine, FlutterEngineCache.getInstance().get(AndroidAppRuntime.ENGINE_ID))
            assertTrue(engine.dartExecutor.isExecutingDart)
        }
    }
}
