#include <cstdio>
#include <system_error>
std::error_code make_enoent();
int main() { std::printf("eq=%d\n", (int)(make_enoent() == std::errc::no_such_file_or_directory)); return 0; }
