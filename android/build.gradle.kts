plugins {
    id("com.android.application") version "9.5.3" apply false
    // AGP 9 compiles Kotlin itself; this version also applies to it, so every module uses one Kotlin.
    kotlin("jvm") version "2.5.0" apply false
    kotlin("plugin.compose") version "2.5.0" apply false
}
