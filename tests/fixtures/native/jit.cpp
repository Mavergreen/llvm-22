// Compiles one function in this process with LLVM's native target and calls it; prints 42.
#include "llvm/AsmParser/Parser.h"
#include "llvm/ExecutionEngine/Orc/LLJIT.h"
#include "llvm/ExecutionEngine/Orc/ThreadSafeModule.h"
#include "llvm/IR/LLVMContext.h"
#include "llvm/IR/Module.h"
#include "llvm/Support/SourceMgr.h"
#include "llvm/Support/TargetSelect.h"
#include "llvm/Support/raw_ostream.h"
int main() {
  if (llvm::InitializeNativeTarget() || llvm::InitializeNativeTargetAsmPrinter()) { llvm::errs() << "no native target\n"; return 1; }
  llvm::ExitOnError ok("jit: ");
  auto ctx = std::make_unique<llvm::LLVMContext>();
  llvm::SMDiagnostic err;
  auto m = llvm::parseAssemblyString("define i32 @f(i32 %x) { %r = mul i32 %x, 6 ret i32 %r }", err, *ctx);
  if (!m) { err.print("jit", llvm::errs()); return 1; }
  auto jit = ok(llvm::orc::LLJITBuilder().create());
  ok(jit->addIRModule(llvm::orc::ThreadSafeModule(std::move(m), std::move(ctx))));
  llvm::outs() << ok(jit->lookup("f")).toPtr<int(int)>()(7) << "\n";
  return 0;
}
