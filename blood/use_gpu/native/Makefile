# Native GPU backend builds for blood-use-gpu (Metal 4, NVIDIA CUDA, Vulkan Compute)
# Stock `blood build` automatically compiles Metal 4 on macOS and `blood_gpu_cpu.c` on Linux/Windows.
# Run `make cuda` or `make vulkan` on Linux/Windows to enable native GPU auto-dispatch at runtime.

CC ?= cc
NVCC ?= nvcc
GLSLC ?= glslc

.PHONY: cuda cuda-gds vulkan metal cpu clean

cuda:
	$(NVCC) -O3 -arch=native --shared -Xcompiler -fPIC blood_gpu_cuda.cu -o libblood_gpu_cuda.so

cuda-gds:
	$(NVCC) -O3 -arch=native -DBLOOD_USE_GDS --shared -Xcompiler -fPIC blood_gpu_cuda.cu -lcufile -o libblood_gpu_cuda.so

vulkan:
	$(GLSLC) -O blood_gpu_vulkan.comp -o blood_gpu_vulkan.spv
	$(CC) -O3 -std=c99 -shared -fPIC blood_gpu_vulkan.c -lvulkan -o libblood_gpu_vulkan.so

metal:
	clang -O3 -fobjc-arc -Wall -Wextra -fsyntax-only blood_gpu_metal.m

cpu:
	$(CC) -O3 -std=c99 -Wall -Wextra -shared -fPIC blood_gpu_cpu.c -o libblood_gpu_cpu.so

clean:
	rm -f libblood_gpu_cuda.so libblood_gpu_vulkan.so libblood_gpu_cpu.so blood_gpu_vulkan.spv
