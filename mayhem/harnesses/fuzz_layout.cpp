// bespoke_layout: a JSON layout (layouts/*.json, the layout half of a .bsk) through the app's own
// ModularSynth::LoadLayoutFromString (Source/ModularSynth.cpp): ofxJSONElement::parse, then LoadLayout,
// which builds every listed module via ModuleFactory and applies its saved settings.
#include "bespoke_headless.h"

extern "C" int LLVMFuzzerInitialize(int*, char***)
{
   bespoke_fuzz::Boot();
   return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
   ModularSynth* synth = bespoke_fuzz::Boot();
   synth->LoadLayoutFromString(std::string(reinterpret_cast<const char*>(data), size));
   return 0;
}
