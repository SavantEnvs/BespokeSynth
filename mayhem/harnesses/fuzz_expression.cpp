// Fuzzes the expression strings Bespoke stores in patches and compiles with exprtk
// (`expression` modulator, `waveshaper`, `noteexpression`, and slider "x+=..." entry).
// Mirrors ModulatorExpression's setup (Source/ModulatorExpression.cpp): a float symbol table with
// x, t, a..e plus the built-in constants, parser.compile(text), and evaluation when it compiles.
#include <cstddef>
#include <cstdint>
#include <string>
#include "exprtk.hpp"

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size)
{
   std::string text(reinterpret_cast<const char*>(data), size);

   float x = 0, t = 0, a = 0.5f, b = 0.25f, c = 1, d = 2, e = 3;
   exprtk::symbol_table<float> symbols;
   symbols.add_variable("x", x);
   symbols.add_variable("t", t);
   symbols.add_variable("a", a);
   symbols.add_variable("b", b);
   symbols.add_variable("c", c);
   symbols.add_variable("d", d);
   symbols.add_variable("e", e);
   symbols.add_constants();

   exprtk::expression<float> expression;
   expression.register_symbol_table(symbols);

   exprtk::parser<float> parser;
   if (parser.compile(text, expression))
   {
      // ModulatorExpression::Value evaluates per sample with the modulator input in x and time in t.
      for (int i = 0; i < 4; ++i)
      {
         x = i * 0.25f;
         t = i * 10.0f;
         volatile float v = expression.value();
         (void)v;
      }
   }
   return 0;
}
