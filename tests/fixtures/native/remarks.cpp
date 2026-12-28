#include <dlfcn.h>
#include <cstdio>

int main(int argc, char **argv) {
  if (argc != 2)
    return 2;
  void *remarks = dlopen(argv[1], RTLD_LOCAL | RTLD_NOW);
  if (!remarks || !dlsym(remarks, "LLVMRemarkVersion") ||
      !dlsym(remarks, "LLVMRemarkParserCreateYAML")) {
    std::fprintf(stderr, "%s\n", dlerror());
    return 1;
  }
  return 0;
}
