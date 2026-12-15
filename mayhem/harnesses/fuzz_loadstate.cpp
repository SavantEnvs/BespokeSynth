// bespoke_loadstate: a .bsk savestate through the app's own File > Load path, ModularSynth::LoadState
// (Source/ModularSynth.cpp): LoadStateHeader, the JSON layout via LoadLayoutFromString -> LoadLayout ->
// ModuleContainer::LoadModules, then every module's binary LoadState from the same stream.
#include "bespoke_headless.h"

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
   bespoke_fuzz::Boot();
   return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
   ModularSynth* synth = bespoke_fuzz::Boot();
   synth->LoadState(bespoke_fuzz::WriteInput(data, size, "fuzz.bsk"));
   return 0;
}
