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
    val subprojectBuildDir: Directory = rootProject.layout.buildDirectory.dir(project.name).get()
    // Avoid overriding buildDirectory for external plugins located on a different drive
    if (project.projectDir.path.startsWith(rootProject.projectDir.path.substring(0, 2))) {
        project.layout.buildDirectory.value(subprojectBuildDir)
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

