allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// Certains plugins (file_picker -> flutter_plugin_android_lifecycle) exigent
// compileSdk 36. On le force sur tout module Android qui vise plus bas.
fun forceCompileSdk36(project: Project) {
    val android = project.extensions.findByName("android") ?: return
    val current = runCatching {
        android.javaClass.getMethod("getCompileSdk").invoke(android) as? Int
    }.getOrNull()
    if (current == null || current < 36) {
        runCatching {
            android.javaClass
                .getMethod("setCompileSdk", Integer::class.java)
                .invoke(android, 36)
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
    if (project.state.executed) {
        forceCompileSdk36(project)
    } else {
        project.afterEvaluate { forceCompileSdk36(project) }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
