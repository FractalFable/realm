# The file that people get and start. Apart from the app, which Flutter builds:
#   cmake -S apps/corsair/windows/launcher -B <folder> -A x64
#   cmake --build <folder> --config Release
cmake_minimum_required(VERSION 3.15)
project(corsair_launcher LANGUAGES CXX RC)

# It has to run where nothing else is installed.
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded")

add_executable(corsair_launcher WIN32 launcher.cpp launcher.rc)
target_compile_features(corsair_launcher PRIVATE cxx_std_17)
target_compile_definitions(corsair_launcher PRIVATE UNICODE _UNICODE NOMINMAX WIN32_LEAN_AND_MEAN)
target_link_libraries(corsair_launcher PRIVATE advapi32 gdi32 ole32 shell32 user32 uuid)
if(MSVC)
  target_compile_options(corsair_launcher PRIVATE /W4 /WX /EHsc)
  # The manifest is in launcher.rc.
  target_link_options(corsair_launcher PRIVATE /MANIFEST:NO)
endif()
