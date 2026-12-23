#include <cerrno>
#include <system_error>
std::error_code make_enoent() { return std::error_code(ENOENT, std::generic_category()); }
