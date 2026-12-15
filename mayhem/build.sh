#!/usr/bin/env bash
#
# mayhem/build.sh — build BespokeSynth itself (upstream's CMake, JUCE from the libs/JUCE submodule)
# with sanitizers + SanCov, the app-level harnesses linked against it, the parser harnesses, and the
# functional test suites.
#
#   bespoke_loadstate    .bsk savestate -> ModularSynth::LoadState (the app's own code, headless)
#   bespoke_layout       JSON layout    -> ModularSynth::LoadLayoutFromString (the app's own code)
#   bespoke_scl / bespoke_kbm   .scl/.kbm tuning import (libs/tuning-library, as Scale.cpp calls it)
#   bespoke_expression          expression strings (libs/exprtk, as ModulatorExpression.cpp sets it up)
#   bespoke_layout_json         layout JSON front end (libs/json/jsoncpp, as ofxJSONElement::parse calls it)
# All sources come from the checkout and its submodules (mayhem.yml checks them out recursively; the
# superproject pins each commit). Nothing is fetched: build.sh runs offline and can be re-run.
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"
TUNING=libs/tuning-library
EXPRTK=libs/exprtk
JSONCPP=libs/json/jsoncpp
for d in "$TUNING/include" "$EXPRTK/include" "$JSONCPP/include" libs/JUCE/modules libs/ableton-link/modules/asio-standalone/asio; do
  [ -d "$d" ] || { echo "missing submodule source $d (check out with --recurse-submodules)" >&2; exit 1; }
done
OUT="$SRC/mayhem/out"          # gitignored by mayhem/.gitignore
mkdir -p "$OUT"

CXXFLAGS_FUZZ="-std=c++17 -O1 $SANITIZER_FLAGS $DEBUG_FLAGS"

# Shared pieces: the LSan-off hook and the run-once driver (compiled as C so its
# LLVMFuzzerTestOneInput reference keeps C linkage).
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.cc -o "$OUT/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$OUT/standalone_main.o"

# Two object sets: fuzz objects carry SanCov (-fsanitize=fuzzer-no-link) so libFuzzer sees coverage;
# standalone objects don't, so the -standalone reproducers need no libFuzzer runtime.
COV_FLAGS="-fsanitize=fuzzer-no-link"
mkdir -p "$OUT/fuzz/jsoncpp" "$OUT/standalone/jsoncpp"

# jsoncpp, the same three sources libs/json/CMakeLists.txt builds, instrumented (it is the fuzzed code).
for kind in fuzz standalone; do
  extra=""; [ "$kind" = fuzz ] && extra="$COV_FLAGS"
  for f in json_reader json_value json_writer; do
    $CXX $CXXFLAGS_FUZZ $extra -I"$JSONCPP/include" -c "$JSONCPP/src/lib_json/$f.cpp" \
        -o "$OUT/$kind/jsoncpp/$f.o" &
  done
done
wait

build_harness() { # name source include-dir [with-jsoncpp]
  local name=$1 src=$2 inc=$3 json=${4:-}
  local fobjs=() sobjs=()
  if [ -n "$json" ]; then
    fobjs=("$OUT"/fuzz/jsoncpp/*.o); sobjs=("$OUT"/standalone/jsoncpp/*.o)
  fi
  $CXX $CXXFLAGS_FUZZ $COV_FLAGS -I"$inc" -c "$src" -o "$OUT/fuzz/$name.o" &
  $CXX $CXXFLAGS_FUZZ -I"$inc" -c "$src" -o "$OUT/standalone/$name.o" &
  wait
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$OUT/fuzz/$name.o" ${fobjs[@]+"${fobjs[@]}"} \
      "$OUT/lsan_off.o" -o "$SRC/$name"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$OUT/standalone_main.o" "$OUT/standalone/$name.o" ${sobjs[@]+"${sobjs[@]}"} \
      "$OUT/lsan_off.o" -o "$SRC/$name-standalone"
}

build_harness bespoke_scl         mayhem/harnesses/fuzz_scl.cpp         "$TUNING/include" &
build_harness bespoke_kbm         mayhem/harnesses/fuzz_kbm.cpp         "$TUNING/include" &
build_harness bespoke_expression  mayhem/harnesses/fuzz_expression.cpp  "$EXPRTK/include" &
build_harness bespoke_layout_json mayhem/harnesses/fuzz_layout_json.cpp "$JSONCPP/include" json &
fail=0; for j in $(jobs -p); do wait "$j" || fail=1; done
[ "$fail" -eq 0 ] || { echo "harness build failed" >&2; exit 1; }

# ---- BespokeSynth itself: upstream's own CMake build of Source/ + JUCE, sanitized and SanCov-instrumented
# (it is the fuzzed code). Python scripting and plugin hosting are off: neither is needed to load a
# savestate (script modules still load, they just don't run). The upstream executable is built too; its
# link line is reused for the harnesses with the harness object in place of Main.cpp (START_JUCE_APPLICATION).
APP="$OUT/app"
APP_FLAGS="$SANITIZER_FLAGS $COV_FLAGS $DEBUG_FLAGS -O1"
cmake -S "$SRC" -B "$APP" -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DBESPOKE_ENABLE_PYTHON=OFF -DBESPOKE_ENABLE_PLUGIN_HOSTING=OFF -DBESPOKE_USE_CCACHE=OFF \
    -DCMAKE_C_FLAGS="$APP_FLAGS" -DCMAKE_CXX_FLAGS="$APP_FLAGS" \
    -DCMAKE_C_FLAGS_RELWITHDEBINFO= -DCMAKE_CXX_FLAGS_RELWITHDEBINFO=
cmake --build "$APP" --target BespokeSynth -j"$MAYHEM_JOBS"

APPDIR=Source/CMakeFiles/BespokeSynth.dir
APPEXE=Source/BespokeSynth_artefacts/RelWithDebInfo/BespokeSynth
# The exact compile line of an app source (same defines, includes and PCH), minus its output/dep args.
APP_CXX=$(cd "$APP" && ninja -t commands "$APPDIR/ModularSynth.cpp.o" | tail -n1 | sed -E 's/ -MD .*$//')
# The exact link line of the app, up to (not including) the install step chained after it.
APP_LINK=$(cd "$APP" && ninja -t commands "$APPEXE" | tail -n1 | sed -E 's/^: && //; s/ && cd .*$//')
case "$APP_LINK" in *" $APPDIR/Main.cpp.o "*" -o $APPEXE "*) ;; *) echo "unexpected app link line" >&2; exit 1;; esac

build_app_harness() { # name source
  local name=$1 src=$2
  # eval: the ninja command lines carry shell quoting (e.g. -DJUCE_JACK_CLIENT_NAME=\"BespokeSynth\").
  (cd "$APP" && eval "$APP_CXX -I'$SRC/mayhem/harnesses' -o '$APP/$name.o' -c '$SRC/$src'")
  local link=${APP_LINK/ $APPDIR\/Main.cpp.o / $name.o }
  (cd "$APP" && eval "${link/ -o $APPEXE / -o '$SRC/$name' $LIB_FUZZING_ENGINE '$OUT/lsan_off.o' }")
  (cd "$APP" && eval "${link/ -o $APPEXE / -o '$SRC/$name-standalone' '$OUT/standalone_main.o' '$OUT/lsan_off.o' }")
}
build_app_harness bespoke_loadstate mayhem/harnesses/fuzz_loadstate.cpp
build_app_harness bespoke_layout    mayhem/harnesses/fuzz_layout.cpp

# Functional suites, with NORMAL flags, against the same submodule sources the harnesses fuzz.
# test.sh runs them.
# 1) tuning-library's own Catch2 tests (tests/alltests.cpp): the .scl/.kbm parsers and Tuning.
#    Catch2 v2 predates glibc 2.34 (non-constant SIGSTKSZ); disable its signal handler to build.
$CXX -std=c++17 -O1 -DCATCH_CONFIG_NO_POSIX_SIGNALS $COVERAGE_FLAGS -I"$TUNING/include" -I"$TUNING/libs/catch2" \
    "$TUNING/tests/alltests.cpp" -o "$OUT/tuning-library-tests" &
# 2) jsoncpp's own unit tests (src/test_lib_json): the reader/value/writer the layout target fuzzes.
$CXX -std=c++17 -O1 $COVERAGE_FLAGS -I"$JSONCPP/include" \
    "$JSONCPP"/src/test_lib_json/{main,jsontest,fuzz}.cpp \
    "$JSONCPP"/src/lib_json/{json_reader,json_value,json_writer}.cpp -o "$OUT/jsoncpp-tests" &
fail=0; for j in $(jobs -p); do wait "$j" || fail=1; done
[ "$fail" -eq 0 ] || { echo "test suite build failed" >&2; exit 1; }
echo "build.sh: done"
