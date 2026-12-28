# Clients look up the parser on the libRemarks handle. On x86_64 macOS,
# ctypes.CDLL(path).LLVMRemarkParserCreateYAML resolved with .5 but reported
# "symbol not found" with -dead_strip_dylibs alone. Keep its provider.
cmake_language(DEFER CALL target_link_options Remarks PRIVATE
  "LINKER:-needed_library,$<TARGET_FILE:LLVM>")
