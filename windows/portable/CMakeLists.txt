# La versión portable: un programa pequeño con todo Buzón dentro. PAYLOAD es la carpeta de
# buzon.cab, que crea windows/instalador/preparar.ps1.
cmake_minimum_required(VERSION 3.15)
project(buzon_portable LANGUAGES CXX RC)

add_executable(portable WIN32 main.cpp portable.rc portable.manifest)
target_compile_features(portable PRIVATE cxx_std_17)
target_compile_definitions(portable PRIVATE UNICODE _UNICODE NOMINMAX)
target_link_libraries(portable PRIVATE setupapi shell32 ole32 user32)
target_include_directories(portable PRIVATE "${PAYLOAD}")
set_source_files_properties(portable.rc PROPERTIES OBJECT_DEPENDS "${PAYLOAD}/buzon.cab")
if(MSVC)
  target_compile_options(portable PRIVATE /W4 /WX /utf-8)
  # Sin depender de las bibliotecas de Visual C++, que van dentro.
  set_property(TARGET portable PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded")
endif()
