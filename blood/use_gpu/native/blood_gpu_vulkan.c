// Cross-vendor Vulkan 1.2 Compute backend for stock Blood 0.0.24 (`use_gpu` FFI).
// Supports NVIDIA, AMD, Intel, Qualcomm Adreno, and ARM Mali on Linux, Windows, and Android.
// Build:
//   glslc -O blood_gpu_vulkan.comp -o blood_gpu_vulkan.spv
//   cc -O3 -std=c99 -shared -fPIC blood_gpu_vulkan.c -lvulkan -o libblood_gpu_vulkan.so
#include <vulkan/vulkan.h>
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

#if defined(_WIN32)
#define BLOOD_EXPORT __declspec(dllexport)
#else
#define BLOOD_EXPORT __attribute__((visibility("default")))
#endif

typedef struct {
    int initialized;
    int ready;
    VkInstance instance;
    VkPhysicalDevice phys;
    VkDevice device;
    uint32_t queue_family;
    VkQueue queue;
    VkCommandPool cmd_pool;
    VkDescriptorSetLayout ds_layout;
    VkPipelineLayout pipe_layout;
    VkPipeline pipeline;
} BloodVkCtx;

static BloodVkCtx g_vk = {0};

static uint32_t find_mem_type(VkPhysicalDevice phys, uint32_t type_bits, VkMemoryPropertyFlags props) {
    VkPhysicalDeviceMemoryProperties mp;
    vkGetPhysicalDeviceMemoryProperties(phys, &mp);
    for (uint32_t i = 0; i < mp.memoryTypeCount; i++) {
        if ((type_bits & (1u << i)) && ((mp.memoryTypes[i].propertyFlags & props) == props)) {
            return i;
        }
    }
    return UINT32_MAX;
}

static uint32_t *read_spv_file(const char *path, size_t *out_bytes) {
    FILE *fp = fopen(path, "rb");
    if (!fp) return NULL;
    fseek(fp, 0, SEEK_END);
    long sz = ftell(fp);
    fseek(fp, 0, SEEK_SET);
    if (sz <= 0 || (sz % 4) != 0) { fclose(fp); return NULL; }
    uint32_t *buf = (uint32_t *)malloc((size_t)sz);
    if (!buf) { fclose(fp); return NULL; }
    if (fread(buf, 1, (size_t)sz, fp) != (size_t)sz) { free(buf); fclose(fp); return NULL; }
    fclose(fp);
    *out_bytes = (size_t)sz;
    return buf;
}

static int ensure_vulkan(void) {
    if (g_vk.initialized) return g_vk.ready;
    g_vk.initialized = 1;

    VkApplicationInfo app = {0};
    app.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
    app.pApplicationName = "blood-use-gpu";
    app.apiVersion = VK_API_VERSION_1_2;

    VkInstanceCreateInfo ici = {0};
    ici.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    ici.pApplicationInfo = &app;
    if (vkCreateInstance(&ici, NULL, &g_vk.instance) != VK_SUCCESS) return 0;

    uint32_t dev_cnt = 0;
    vkEnumeratePhysicalDevices(g_vk.instance, &dev_cnt, NULL);
    if (dev_cnt == 0) return 0;
    VkPhysicalDevice *devs = (VkPhysicalDevice *)malloc(dev_cnt * sizeof(VkPhysicalDevice));
    if (!devs) return 0;
    vkEnumeratePhysicalDevices(g_vk.instance, &dev_cnt, devs);

    g_vk.phys = VK_NULL_HANDLE;
    g_vk.queue_family = UINT32_MAX;
    int best_rank = -1;
    for (uint32_t i = 0; i < dev_cnt; i++) {
        VkPhysicalDeviceProperties props;
        vkGetPhysicalDeviceProperties(devs[i], &props);
        int rank = (props.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU) ? 3 :
                   (props.deviceType == VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU) ? 2 : 1;
        uint32_t qf_cnt = 0;
        vkGetPhysicalDeviceQueueFamilyProperties(devs[i], &qf_cnt, NULL);
        VkQueueFamilyProperties *qfs = (VkQueueFamilyProperties *)malloc(qf_cnt * sizeof(VkQueueFamilyProperties));
        if (!qfs) continue;
        vkGetPhysicalDeviceQueueFamilyProperties(devs[i], &qf_cnt, qfs);
        for (uint32_t q = 0; q < qf_cnt; q++) {
            if ((qfs[q].queueFlags & VK_QUEUE_COMPUTE_BIT) && rank > best_rank) {
                best_rank = rank;
                g_vk.phys = devs[i];
                g_vk.queue_family = q;
                break;
            }
        }
        free(qfs);
    }
    free(devs);
    if (g_vk.phys == VK_NULL_HANDLE || g_vk.queue_family == UINT32_MAX) return 0;

    float prio = 1.0f;
    VkDeviceQueueCreateInfo qci = {0};
    qci.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
    qci.queueFamilyIndex = g_vk.queue_family;
    qci.queueCount = 1;
    qci.pQueuePriorities = &prio;

    VkDeviceCreateInfo dci = {0};
    dci.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO;
    dci.queueCreateInfoCount = 1;
    dci.pQueueCreateInfos = &qci;
    if (vkCreateDevice(g_vk.phys, &dci, NULL, &g_vk.device) != VK_SUCCESS) return 0;
    vkGetDeviceQueue(g_vk.device, g_vk.queue_family, 0, &g_vk.queue);

    VkCommandPoolCreateInfo cpci = {0};
    cpci.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO;
    cpci.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
    cpci.queueFamilyIndex = g_vk.queue_family;
    if (vkCreateCommandPool(g_vk.device, &cpci, NULL, &g_vk.cmd_pool) != VK_SUCCESS) return 0;

    const char *spv_env = getenv("BLOOD_GPU_SPV_PATH");
    const char *candidates[3] = {
        spv_env ? spv_env : "",
        "blood_gpu_vulkan.spv",
        "pkg/use_gpu/native/blood_gpu_vulkan.spv"
    };
    uint32_t *spv_code = NULL;
    size_t spv_bytes = 0;
    for (int i = 0; i < 3 && !spv_code; i++) {
        if (candidates[i][0] != '\0') spv_code = read_spv_file(candidates[i], &spv_bytes);
    }
    if (!spv_code) return 0;

    VkShaderModuleCreateInfo smci = {0};
    smci.sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO;
    smci.codeSize = spv_bytes;
    smci.pCode = spv_code;
    VkShaderModule mod = VK_NULL_HANDLE;
    VkResult sr = vkCreateShaderModule(g_vk.device, &smci, NULL, &mod);
    free(spv_code);
    if (sr != VK_SUCCESS) return 0;

    VkDescriptorSetLayoutBinding bindings[2] = {0};
    bindings[0].binding = 0;
    bindings[0].descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
    bindings[0].descriptorCount = 1;
    bindings[0].stageFlags = VK_SHADER_STAGE_COMPUTE_BIT;
    bindings[1].binding = 1;
    bindings[1].descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
    bindings[1].descriptorCount = 1;
    bindings[1].stageFlags = VK_SHADER_STAGE_COMPUTE_BIT;

    VkDescriptorSetLayoutCreateInfo dslci = {0};
    dslci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO;
    dslci.bindingCount = 2;
    dslci.pBindings = bindings;
    if (vkCreateDescriptorSetLayout(g_vk.device, &dslci, NULL, &g_vk.ds_layout) != VK_SUCCESS) {
        vkDestroyShaderModule(g_vk.device, mod, NULL);
        return 0;
    }

    VkPushConstantRange pcr = {0};
    pcr.stageFlags = VK_SHADER_STAGE_COMPUTE_BIT;
    pcr.offset = 0;
    pcr.size = 2 * sizeof(uint32_t);

    VkPipelineLayoutCreateInfo plci = {0};
    plci.sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO;
    plci.setLayoutCount = 1;
    plci.pSetLayouts = &g_vk.ds_layout;
    plci.pushConstantRangeCount = 1;
    plci.pPushConstantRanges = &pcr;
    if (vkCreatePipelineLayout(g_vk.device, &plci, NULL, &g_vk.pipe_layout) != VK_SUCCESS) {
        vkDestroyShaderModule(g_vk.device, mod, NULL);
        return 0;
    }

    VkComputePipelineCreateInfo pci = {0};
    pci.sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO;
    pci.stage.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
    pci.stage.stage = VK_SHADER_STAGE_COMPUTE_BIT;
    pci.stage.module = mod;
    pci.stage.pName = "main";
    pci.layout = g_vk.pipe_layout;
    VkResult pr = vkCreateComputePipelines(g_vk.device, VK_NULL_HANDLE, 1, &pci, NULL, &g_vk.pipeline);
    vkDestroyShaderModule(g_vk.device, mod, NULL);
    if (pr != VK_SUCCESS) return 0;

    g_vk.ready = 1;
    return 1;
}

static int create_host_buffer(VkDeviceSize sz, VkBuffer *buf, VkDeviceMemory *mem) {
    VkBufferCreateInfo bci = {0};
    bci.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
    bci.size = sz;
    bci.usage = VK_BUFFER_USAGE_STORAGE_BUFFER_BIT;
    bci.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
    if (vkCreateBuffer(g_vk.device, &bci, NULL, buf) != VK_SUCCESS) return 0;
    VkMemoryRequirements req;
    vkGetBufferMemoryRequirements(g_vk.device, *buf, &req);
    uint32_t mt = find_mem_type(g_vk.phys, req.memoryTypeBits,
                                VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
    if (mt == UINT32_MAX) { vkDestroyBuffer(g_vk.device, *buf, NULL); return 0; }
    VkMemoryAllocateInfo mai = {0};
    mai.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
    mai.allocationSize = req.size;
    mai.memoryTypeIndex = mt;
    if (vkAllocateMemory(g_vk.device, &mai, NULL, mem) != VK_SUCCESS) {
        vkDestroyBuffer(g_vk.device, *buf, NULL);
        return 0;
    }
    vkBindBufferMemory(g_vk.device, *buf, *mem, 0);
    return 1;
}

// Backend IDs: 0 = CPU, 1 = Metal 4, 2 = NVIDIA CUDA, 3 = Vulkan Compute.
BLOOD_EXPORT uint64_t blood_gpu_available(void) {
    return ensure_vulkan() ? 3ULL : 0ULL;
}

BLOOD_EXPORT uint64_t blood_gpu_soa_filter_count(const uint8_t *flags_bytes, uint64_t byte_len, uint64_t rows, uint64_t category) {
    if (!ensure_vulkan() || !flags_bytes || rows == 0) return 0ULL;
    uint64_t max_rows = byte_len / sizeof(uint32_t);
    if (rows > max_rows) rows = max_rows;
    if (rows == 0) return 0ULL;

    VkDeviceSize in_bytes = (VkDeviceSize)(rows * sizeof(uint32_t));
    VkBuffer b_in = VK_NULL_HANDLE, b_out = VK_NULL_HANDLE;
    VkDeviceMemory m_in = VK_NULL_HANDLE, m_out = VK_NULL_HANDLE;
    if (!create_host_buffer(in_bytes, &b_in, &m_in)) return 0ULL;
    if (!create_host_buffer(sizeof(uint32_t), &b_out, &m_out)) {
        vkDestroyBuffer(g_vk.device, b_in, NULL);
        vkFreeMemory(g_vk.device, m_in, NULL);
        return 0ULL;
    }

    void *mapped = NULL;
    vkMapMemory(g_vk.device, m_in, 0, in_bytes, 0, &mapped);
    memcpy(mapped, flags_bytes, (size_t)in_bytes);
    vkUnmapMemory(g_vk.device, m_in);

    vkMapMemory(g_vk.device, m_out, 0, sizeof(uint32_t), 0, &mapped);
    *(uint32_t *)mapped = 0u;
    vkUnmapMemory(g_vk.device, m_out);

    VkDescriptorPoolSize dps = { VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 2 };
    VkDescriptorPoolCreateInfo dpci = {0};
    dpci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO;
    dpci.maxSets = 1;
    dpci.poolSizeCount = 1;
    dpci.pPoolSizes = &dps;
    VkDescriptorPool dpool = VK_NULL_HANDLE;
    vkCreateDescriptorPool(g_vk.device, &dpci, NULL, &dpool);

    VkDescriptorSetAllocateInfo dsai = {0};
    dsai.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO;
    dsai.descriptorPool = dpool;
    dsai.descriptorSetCount = 1;
    dsai.pSetLayouts = &g_vk.ds_layout;
    VkDescriptorSet dset = VK_NULL_HANDLE;
    vkAllocateDescriptorSets(g_vk.device, &dsai, &dset);

    VkDescriptorBufferInfo bi_in = { b_in, 0, in_bytes };
    VkDescriptorBufferInfo bi_out = { b_out, 0, sizeof(uint32_t) };
    VkWriteDescriptorSet writes[2] = {0};
    writes[0].sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
    writes[0].dstSet = dset;
    writes[0].dstBinding = 0;
    writes[0].descriptorCount = 1;
    writes[0].descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
    writes[0].pBufferInfo = &bi_in;
    writes[1].sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
    writes[1].dstSet = dset;
    writes[1].dstBinding = 1;
    writes[1].descriptorCount = 1;
    writes[1].descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
    writes[1].pBufferInfo = &bi_out;
    vkUpdateDescriptorSets(g_vk.device, 2, writes, 0, NULL);

    VkCommandBufferAllocateInfo cbai = {0};
    cbai.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
    cbai.commandPool = g_vk.cmd_pool;
    cbai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
    cbai.commandBufferCount = 1;
    VkCommandBuffer cb = VK_NULL_HANDLE;
    vkAllocateCommandBuffers(g_vk.device, &cbai, &cb);

    VkCommandBufferBeginInfo cbbi = {0};
    cbbi.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
    cbbi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    vkBeginCommandBuffer(cb, &cbbi);
    vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_COMPUTE, g_vk.pipeline);
    vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_COMPUTE, g_vk.pipe_layout, 0, 1, &dset, 0, NULL);

    uint32_t pc[2] = { (uint32_t)rows, (uint32_t)(category & 0xFu) };
    vkCmdPushConstants(cb, g_vk.pipe_layout, VK_SHADER_STAGE_COMPUTE_BIT, 0, sizeof(pc), pc);
    uint32_t groups = ((uint32_t)rows + 1023u) / 1024u;
    if (groups == 0u) groups = 1u;
    vkCmdDispatch(cb, groups, 1, 1);
    vkEndCommandBuffer(cb);

    VkSubmitInfo si = {0};
    si.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
    si.commandBufferCount = 1;
    si.pCommandBuffers = &cb;
    vkQueueSubmit(g_vk.queue, 1, &si, VK_NULL_HANDLE);
    vkQueueWaitIdle(g_vk.queue);

    uint32_t result = 0u;
    vkMapMemory(g_vk.device, m_out, 0, sizeof(uint32_t), 0, &mapped);
    result = *(const uint32_t *)mapped;
    vkUnmapMemory(g_vk.device, m_out);

    vkFreeCommandBuffers(g_vk.device, g_vk.cmd_pool, 1, &cb);
    vkDestroyDescriptorPool(g_vk.device, dpool, NULL);
    vkDestroyBuffer(g_vk.device, b_out, NULL);
    vkDestroyBuffer(g_vk.device, b_in, NULL);
    vkFreeMemory(g_vk.device, m_out, NULL);
    vkFreeMemory(g_vk.device, m_in, NULL);
    return (uint64_t)result;
}

BLOOD_EXPORT uint64_t blood_gpu_promote_pcore_qos(void) {
    return ensure_vulkan() ? 1ULL : 0ULL;
}
