cmake_minimum_required(VERSION 3.20)
# CXX alone: LLVMSupport's exports name ASM and C as link languages (build/merge-slice-texts.sh), and a project
# that enables neither must still link it.
project(llvm22_native CXX)
set(CMAKE_CXX_STANDARD 17)
find_package(LLVM ${LLVM_WANT} REQUIRED CONFIG)
message(STATUS "LLVM_HOST_TRIPLE=${LLVM_HOST_TRIPLE} LLVM_NATIVE_ARCH=${LLVM_NATIVE_ARCH} LLVM_TARGET_TRIPLE=${LLVM_TARGET_TRIPLE}")
include_directories(${LLVM_INCLUDE_DIRS})
add_definitions(${LLVM_DEFINITIONS})
add_compile_options(-fno-rtti)
add_executable(jit jit.cpp)
target_link_libraries(jit PRIVATE LLVM)
add_executable(support support.cpp)
target_link_libraries(support PRIVATE LLVMSupport)
