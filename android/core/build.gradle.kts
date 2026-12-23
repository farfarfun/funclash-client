import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.gradle.process.ExecOperations
import javax.inject.Inject

plugins {
    id("com.android.library")
}

android {
    namespace = "com.farfarfun.funclash.core"
    compileSdk = libs.versions.compileSdk.get().toInt()
    ndkVersion = libs.versions.ndkVersion.get()

    defaultConfig {
        minSdk = libs.versions.minSdk.get().toInt()
        consumerProguardFiles("consumer-rules.pro")
    }

    // :app strips what it packages; Crashlytics symbolication needs the unstripped libraries to reach its merge.
    packaging {
        jniLibs {
            keepDebugSymbols += "**/*.so"
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

abstract class BuildCore @Inject constructor(private val exec: ExecOperations) : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val sources: ConfigurableFileCollection

    @get:Internal
    abstract val crate: DirectoryProperty

    @get:Internal
    abstract val ndk: DirectoryProperty

    @get:Input
    abstract val targets: ListProperty<String>

    @get:Input
    abstract val api: Property<Int>

    @get:Input
    abstract val release: Property<Boolean>

    @get:Input
    abstract val ndkVersion: Property<String>

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    @TaskAction
    fun build() {
        val output = outputDirectory.get().asFile
        output.deleteRecursively()
        val arguments = mutableListOf("ndk", "--platform", api.get().toString(), "-o", output.absolutePath)
        targets.get().forEach { arguments.addAll(listOf("-t", it)) }
        arguments.addAll(listOf("build", "--lib", "--locked"))
        if (release.get()) arguments.add("--release")
        exec.exec {
            workingDir(crate.get().asFile)
            environment("ANDROID_NDK_HOME", ndk.get().asFile.absolutePath)
            commandLine(listOf("cargo") + arguments)
        }
    }
}

val abis = mapOf("android-arm" to "armeabi-v7a", "android-arm64" to "arm64-v8a", "android-x64" to "x86_64")
val requested = providers.gradleProperty("target-platform").map { platforms ->
    platforms.split(",").map { abis.getValue(it.trim()) }
}.orElse(abis.values.toList())

androidComponents {
    onVariants { variant ->
        val build = tasks.register<BuildCore>("build${variant.name.replaceFirstChar { it.uppercase() }}Core") {
            crate.set(rootProject.layout.projectDirectory.dir("../core"))
            for (module in listOf("common", "native", "profile")) {
                sources.from(rootProject.fileTree("../../funclash-api/$module") { include("src/**/*.rs", "Cargo.toml") })
            }
            sources.from(crate.asFileTree.matching {
                exclude("target/**")
                include("**/*.rs", "**/Cargo.*", "**/*.md")
            })
            ndk.set(androidComponents.sdkComponents.ndkDirectory)
            ndkVersion.set(libs.versions.ndkVersion)
            api.set(libs.versions.minSdk.get().toInt())
            targets.set(requested)
            release.set(variant.buildType != "debug")
            outputDirectory.set(layout.buildDirectory.dir("jni/${variant.name}"))
        }
        variant.sources.jniLibs?.addGeneratedSourceDirectory(build, BuildCore::outputDirectory)
    }
}
