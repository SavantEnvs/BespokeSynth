// Fuzzes the JSON layout text Bespoke reads from .bsk savestates, legacy .json layouts and prefabs.
// Mirrors ofxJSONElement::parse (Source/ofxJSONElement.cpp): a default CharReaderBuilder reader over
// the whole string. A document that parses is written back out, as ModularSynth::SaveLayout does.
#include <cstddef>
#include <cstdint>
#include <memory>
#include <string>
#include "json/json.h"

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
   std::string text(reinterpret_cast<const char*>(data), size);
   Json::CharReaderBuilder rb;
   std::unique_ptr<Json::CharReader> reader(rb.newCharReader());
   Json::Value root;
   std::string errors;
   if (!reader->parse(text.c_str(), text.c_str() + text.size(), &root, &errors))
      return 0;
   Json::StreamWriterBuilder wb;
   std::string out = Json::writeString(wb, root);
   (void)out;
   return 0;
}
