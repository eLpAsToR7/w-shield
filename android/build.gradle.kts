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
subprojects {
    project.evaluationDependsOn(":app")
}

// Certains plugins (file_picker -> flutter_plugin_android_lifecycle) exigent
// compileSdk 36. On le force sur tout module Android qui vise plus bas.
subprojects {
    afterEvaluate {
        val android = extensions.findByName("android") ?: return@afterEvaluate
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
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
