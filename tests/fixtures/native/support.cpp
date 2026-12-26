// Uses the static LLVMSupport alone, BLAKE3 included (assembly on x86_64, C on arm64); prints the hash's first byte.
#include "llvm/ADT/StringRef.h"
#include "llvm/Support/BLAKE3.h"
#include "llvm/Support/raw_ostream.h"
int main() {
  llvm::BLAKE3 h;
  h.update(llvm::StringRef("abc"));
  llvm::outs().write_hex(h.final()[0]);
  llvm::outs() << "\n";
  return 0;
}
