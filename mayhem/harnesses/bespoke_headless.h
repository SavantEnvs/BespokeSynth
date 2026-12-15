// Boots BespokeSynth's own ModularSynth in-process and headless, the way MainContentComponent does
// (Source/MainComponent.cpp: UserPrefs.Init, SetGlobalSampleRateAndBufferSize, ModularSynth::Setup),
// minus the window, the GL context and the audio device. Shared by the app-level harnesses.
#pragma once
#include <juce_audio_devices/juce_audio_devices.h>
#include <juce_audio_formats/juce_audio_formats.h>
#include <juce_gui_basics/juce_gui_basics.h>
#include "ModularSynth.h"
#include "SynthGlobals.h"
#include "UserPrefs.h"

#include <cstdio>
#include <cstdlib>
#include <string>
#include <unistd.h>

// Defined in Main.cpp, which the harness replaces (it holds START_JUCE_APPLICATION); only the plugin scanner uses it.
juce::ApplicationProperties& getAppProperties()
{
   static juce::ApplicationProperties props;
   return props;
}

namespace bespoke_fuzz
{
inline std::string& ScratchDir()
{
   static std::string dir;
   return dir;
}

inline ModularSynth* Boot()
{
   static ModularSynth* synth = nullptr;
   if (synth != nullptr)
      return synth;

   // Scratch user-data dir (ofToDataPath reads BESPOKE_DATA_DIR on first use). A small record buffer keeps
   // Setup from allocating the default 30 minutes of audio.
   const char* tmp = getenv("TMPDIR");
   std::string tmpl = std::string(tmp && *tmp ? tmp : "/tmp") + "/bespoke-fuzz-XXXXXX";
   if (mkdtemp(tmpl.data()) == nullptr)
      abort();
   ScratchDir() = tmpl;
   setenv("BESPOKE_DATA_DIR", tmpl.c_str(), 1);
   if (FILE* f = fopen((tmpl + "/userprefs.json").c_str(), "w"))
   {
      fputs("{\"record_buffer_length_minutes\": 1, \"autosave\": false}\n", f);
      fclose(f);
   }

   new juce::ScopedJuceInitialiser_GUI(); // MessageManager etc., as JUCEApplication would set up
   static juce::AudioDeviceManager deviceManager;
   static juce::AudioFormatManager formatManager;
   formatManager.registerBasicFormats();
   static juce::Component mainComponent; // stands in for MainContentComponent; never shown

   synth = new ModularSynth();
   UserPrefs.Init();
   SetGlobalSampleRateAndBufferSize(UserPrefs.samplerate.Get(), UserPrefs.buffersize.Get());
   synth->Setup(&deviceManager, &formatManager, &mainComponent, nullptr);
   synth->InitIOBuffers(2, 2);
   return synth;
}

// Writes one input to a file in the scratch dir and returns its path (the loaders take a path).
inline std::string WriteInput(const uint8_t* data, size_t size, const char* name)
{
   std::string path = ScratchDir() + "/" + name;
   FILE* f = fopen(path.c_str(), "wb");
   if (f == nullptr)
      abort();
   if (size > 0)
      fwrite(data, 1, size, f);
   fclose(f);
   return path;
}
}
