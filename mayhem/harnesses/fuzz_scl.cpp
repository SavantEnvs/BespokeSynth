// Fuzzes the .scl (Scala scale) import path of Bespoke's `scale` module.
// Mirrors Scale::UpdateTuningTable (Source/Scale.cpp, kIntonation_SclFile): the file's contents are
// parsed with Tunings::parseSCLData, combined with the default keyboard mapping that Bespoke builds
// from its reference pitch/frequency, and the 256-entry tuning table is filled. TuningError is the
// library's documented rejection of malformed input and Bespoke catches it, so the harness does too.
#include <cstddef>
#include <cstdint>
#include <string>
#include "Tunings.h"

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
   std::string scl(reinterpret_cast<const char*>(data), size);
   float table[256];
   try
   {
      Tunings::Scale scale = Tunings::parseSCLData(scl);
      Tunings::KeyboardMapping mapping = Tunings::startScaleOnAndTuneNoteTo(60, 69, 440.0);
      Tunings::Tuning tuning(scale, mapping);
      for (int i = 0; i < 256; ++i)
         table[i] = (float)tuning.logScaledFrequencyForMidiNote(i - 128);
      std::string desc = "scale: " + scale.description + "\nmapping: " + mapping.rawText;
      (void)desc;
   }
   catch (const Tunings::TuningError&)
   {
   }
   (void)table;
   return 0;
}
