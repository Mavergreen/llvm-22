// Parses one IR function through libLLVM.dylib and prints its name.
#include "llvm/AsmParser/Parser.h"
#include "llvm/IR/LLVMContext.h"
#include "llvm/IR/Module.h"
#include "llvm/Support/SourceMgr.h"
#include "llvm/Support/raw_ostream.h"
int main() {
  llvm::LLVMContext ctx;
  llvm::SMDiagnostic err;
  auto m = llvm::parseAssemblyString("define i32 @f() { ret i32 7 }", err, ctx);
  if (!m) { err.print("consumer", llvm::errs()); return 1; }
  for (auto &fn : *m) llvm::outs() << fn.getName() << "\n";
  return 0;
}
