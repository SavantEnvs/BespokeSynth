// Fuzzes the .kbm (Scala keyboard mapping) import path of Bespoke's `scale` module.
// Mirrors Scale::UpdateTuningTable (Source/Scale.cpp, kIntonation_SclFile) with no .scl loaded: the
// scale is evenTemperament12NoteScale(), the mapping comes from Tunings::parseKBMData, and the
// 256-entry tuning table is filled. TuningError is the documented rejection; Bespoke catches it.
#include <cstddef>
#include <cstdint>
#include <string>
#include "Tunings.h"

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
   std::string kbm(reinterpret_cast<const char*>(data), size);
   float table[256];
   try
   {
      Tunings::Scale scale = Tunings::evenTemperament12NoteScale();
      Tunings::KeyboardMapping mapping = Tunings::parseKBMData(kbm);
      Tunings::Tuning tuning(scale, mapping);
      for (int i = 0; i < 256; ++i)
         table[i] = (float)tuning.logScaledFrequencyForMidiNote(i - 128);
   }
   catch (const Tunings::TuningError&)
   {
   }
   (void)table;
   return 0;
}
