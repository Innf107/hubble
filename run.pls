#!/usr/bin/env polaris
description: "Benchmark runner for vega. Also shows comparisons with GHC and rustc"
options {
    "--categories" (*) as selectedCategories: "The benchmark categories to run. Defaults to running all benchmarks"
    "-f" "--vega-flag" (*) as vegaFlags: "Flags to pass to the vega compiler"
    "--check-correctness" as checkCorrectness: "Verify that all benchmark implementations agree on their result"
    "--min-runs" (minRuns = "40"): "The minimum number of runs to execute per benchmark per language"
    "--warmup" (warmup = "10"): "Number of warmup runs per benchmark per language"

    "--skip-snapshots" as skipSnapshots: "Don't run any of the saved snapshots"
    "--skip-ghc" as skipGHC: "Don't compare against GHC"
    "--skip-rust" as skipRust: "Don't compare against rust"

    "--snapshot" (snapshotToSave = ""): "Save a checkpoint of the currently compiled binary under the given name to compare against later"
    "--list-snapshots" as listSnapshots: "List the saved snapshots. This doesn't run any benchmarks"
    "--remove-snapshot" (snapshotToRemove = ""): "Remove a previously saved checkpoint. This doesn't run any benchmarks"
}


module List = import("@std/list.pls")

let confirmationPrompt(prompt) = {
    let confirmation = !bash "-c" "read -n 1 -p '${prompt} [y/N]> '; echo $REPLY"
    confirmation == "y" || confirmation == "Y"
}

let doesFileExist(path) = try {
    let _ = !bash "-c" "stat ${path} 2> /dev/null"
    true
} with {
    CommandFailure(_) -> false
}

let basePath = !readlink "-f" (scriptLocal("."))

chdir(basePath)

!mkdir "-p" ".build"
!mkdir "-p" ".build/snapshots"

if listSnapshots then {
    !ls ".build/snapshots"
    exit(0)
} else {}

if snapshotToRemove != "" then {
    # read is a bash command, not an executable
    let confirmation = confirmationPrompt("Delete snapshot ${snapshotToRemove}?"); 
    if confirmation then {
        !rm "-rf" ".build/snapshots/${snapshotToRemove}"
        ()
    } else {}
    exit(0)
} else {}

if snapshotToSave != "" && doesFileExist(".build/snapshots/${snapshotToSave}") then {
    let override = confirmationPrompt("Snapshot ${snapshotToSave} already exists. Do you want to override it?")
    if not override then {
        exit(0)
    } else {}
} else {}

# TODO: it would be nice to check that the categories are valid here
let categories = match selectedCategories {
    [] -> ["benchmarksgame"]
    _ -> selectedCategories
}

let benchmarks = lines(!find categories "-mindepth" 1 "-maxdepth" 1)

let buildVega(path) = {
    chdir(path)

    !vega "build" "-O3" vegaFlags

    chdir(basePath)
    !mv "${path}/a.out" ".build/${!basename path}-vega"

    if snapshotToSave != "" then {
        !mkdir "-p" ".build/snapshots/${snapshotToSave}/"
        !cp ".build/${!basename path}-vega" ".build/snapshots/${snapshotToSave}/${!basename path}"
        ()
    } else {}
}

let buildRust(path) = {
    !rustc "-O" "${path}/src-rust/main.rs" "-o" ".build/${!basename path}-rust" "--allow" "warnings"
    ()
}

let buildHaskell(path) = {
    !ghc 
        "-O2"
        "-package" "text"
        "${path}/src-ghc/Main.hs"
        "-o" ".build/${!basename path}-ghc"
        "-v0"
        "-Wno-everything"
        "-threaded"
        "-rtsopts"
        "-with-rtsopts=-N"
    ()
}

List.for(benchmarks, \path -> {
    print("\e[1m\e[34m~~~~~~~~~~~~~~~${path}~~~~~~~~~~~~~~~~\e[0m")

    buildVega(path)
    let mainExecutable = ".build/${!basename path}-vega"
    
    let rustExecutable = if not skipRust then {
        buildRust(path)
        [".build/${!basename path}-rust"]
    } else []
    let ghcExecutable = if not skipGHC then {
        buildHaskell(path)
        [".build/${!basename path}-ghc"]
    } else []

    let snapshots = if not skipSnapshots then {
        [ ".build/snapshots/${snapshot}/${!basename path}"
            | let snapshot <- lines(!ls ".build/snapshots/")
            , snapshot != snapshotToSave
            ]
    } else []

    !hyperfine 
        "-N" 
        "--warmup" warmup 
        "--min-runs" minRuns
        mainExecutable
        ghcExecutable
        rustExecutable
        snapshots
    ()
})
