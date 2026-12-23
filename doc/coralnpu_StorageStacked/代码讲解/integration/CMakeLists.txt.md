# CMakeLists.txt：仿真器怎样编译

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../coralnpu_StorageStacked/)。
源码：[integration/CMakeLists.txt](../../../../coralnpu_StorageStacked/integration/CMakeLists.txt)。

`CMakeLists.txt` 指定 CoralNPU 运行器需要编译的源文件，以及要链接的设备库和公共存储库。它负责生成仿真运行器；用户 ELF 由用户程序的构建流程生成。下文先介绍输入和产物，再解释构建关系。

## 输入与输出

输入包括本目录的 C++ 桥接代码、CoralNPU 原生运行库、公共 AXI 存储工程，以及上层构建器提供的依赖路径和链路参数。
本文件构建 `coralnpu_sim`。用户程序 `program.elf` 则由相应项目的 Makefile 单独编译。

## 构建文件按什么顺序处理

| 配置或命令 | 作用 |
| --- | --- |
| `cmake_minimum_required / project` | 要求 CMake 版本不低于 3.20，并启用 C、C++ 和汇编语言。 |
| `CMAKE_CXX_STANDARD 17` | 以 C++17 编译桥接代码。 |
| `add_compile_options(-UNDEBUG)` | 保留断言检查，使运行时的协议约束继续生效。 |
| `PROJECT_ROOT / STORAGE_ROOT` | 根据本目录和传入的 STORAGE_PATH 找到两个工程；构建内部可使用完整路径，用户配置仍填写相对路径。 |
| `AOU_LINK_*` 编译定义 | 将 lane 数、速率、每符号位数和周转时延传给链路代码。 |
| `STORAGE_BUILD_CLI OFF` | 将公共存储作为库链接，不构建它自带的命令行程序。 |
| `STORAGE_MEMSIM_LIBRARY` | 指定已构建的 libstoragestacked_memsim.so。 |
| `add_subdirectory` | 将公共 AXI 工程的构建目标加入当前工程。 |
| `add_executable` | 使用 main.cc、axi_master.cc 和 storage.cc 编译并链接 coralnpu_sim。 |
| `target_include_directories` | 将当前目录和 CoralNPU native 头文件目录加入搜索路径。 |
| `target_link_libraries` | 将 `StorageStacked::axi` 和 `NPU_NATIVE_LIBRARY` 指定的 CoralNPU 设备库链接到运行器。 |

```mermaid
flowchart LR
  A["main.cc + axi_master.cc + storage.cc"] --> D["CMake 编译链接"]
  B["按 L0 与 TCM 容量选择的设备库"] --> D
  C["公共 AXI / UCIe / MEMSIM"] --> D
  D --> E["coralnpu_sim"]
```

## 构建“运行器”和编译“用户程序”有什么区别

`coralnpu_sim` 在现实 Linux 主机上运行，里面包含设备模型、信号桥和存储模型。
`program.elf` 是给模型中的 NPU 执行的程序。两者运行在不同位置，不能互相替代。

`add_executable` 声明要生成一个可执行程序；`target_link_libraries` 告诉链接器
它还需要设备库和公共存储库；`add_subdirectory` 将公共工程的构建目标纳入当前构建。
这里直接引用同级目录中的公共存储源码，integration 不会另行实现一套内存模型。

## 设备库和链路参数如何参与构建

[rtl_build.py](../../../../coralnpu_StorageStacked/coralnpu/runtime/rtl_build.py) 根据 ITCM、DTCM 的容量以及 L0 开关和生效容量选择模型。例如两块 TCM 各 512 KiB、L0 开启且容量为 4 KiB 时，模型标识为 `i512-d512-l01-c4k`，设备库为 `libcoralnpu-i512-d512-l01-c4k.so`。

[platform_build.py](../../../../coralnpu_StorageStacked/coralnpu/runtime/platform_build.py) 把设备库路径传给 `NPU_NATIVE_LIBRARY`，按链路参数和模型标识分别保存构建目录。ITCM 和 DTCM 的读延迟在仿真启动时写入设备，不参与模型标识。

`LINK_LANES` 等值会变为 `AOU_LINK_*` 编译定义。
C++ 看到的是编译时常量，因此改 JSON 后必须使用与之匹配的运行器。
平台构建器负责这件事，main.cc 还会比较实际编译值与运行配置，防止误用旧运行器。

公共 CLI 被关闭，是因为当前程序已有自己的 main 和设备请求来源。
本目录的代码使用 C++17。公共 mem_sim 构建需要更高版本的语言标准，因此要按整套依赖要求准备环境。

修改本文件后，应从仓库根目录运行构建入口，以便同时更新 native 库和预构建的内存库。
如果只需更换负载输入，修改 `user/` 中的 JSON 即可，无需改动这里的链接清单。
