import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins { kotlin("jvm") }

// Java 17 bytecode from whichever JDK runs Gradle, matching the Android app module.
java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}
kotlin { compilerOptions { jvmTarget.set(JvmTarget.JVM_17) } }

dependencies {
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.8.1")
    testImplementation(kotlin("test-junit5"))
    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}

tasks.test { useJUnitPlatform() }

// Parse the trusted bundled sources and build search indexes once on the JVM, off the phone.
val bookAssets = layout.buildDirectory.dir("bookAssets")
tasks.register<JavaExec>("prepareBooks") {
    val input = rootProject.layout.projectDirectory.dir("../Resources")
    inputs.dir(input.dir("Bible Books"))
    inputs.dir(input.dir("Translations"))
    outputs.dir(bookAssets)
    classpath = sourceSets["main"].runtimeClasspath
    mainClass.set("org.versecomparer.core.BookAssets")
    args(input.asFile, bookAssets.get().asFile)
}
