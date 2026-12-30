// Entry point used only in an isolated child of the studio or CLI.
#include <ggml-backend.h>
#include <cstdio>
#include <cstring>
#include <exception>

namespace gt_ace {
int lm_main(int argc, char **argv);
int synth_main(int argc, char **argv);
int understand_main(int argc, char **argv);
}
int gt_cover_main(int argc, char **argv);
int gt_sa3_main(int argc, char **argv);
int mm_synth_main(int argc, char **argv);

static int probe(const char *backend, bool initialize) {
    ggml_backend_dev_t best = nullptr;
    size_t available = 0, total = 0;
    for (size_t i = 0; i < ggml_backend_dev_count(); ++i) {
        auto dev = ggml_backend_dev_get(i);
        const char *name = ggml_backend_dev_name(dev);
        if (std::strncmp(name, backend, std::strlen(backend)) != 0) continue;
        const char *description = ggml_backend_dev_description(dev);
        if (std::strstr(description, "llvmpipe") || std::strstr(description, "lavapipe")) continue;
        size_t free_bytes, total_bytes;
        ggml_backend_dev_memory(dev, &free_bytes, &total_bytes);
        if (!best || free_bytes > available) {
            best = dev;
            available = free_bytes;
            total = total_bytes;
        }
    }
    if (!best) return 1;
    // The live monitor only queries the memory budget. Setup and inference
    // also exercise the backend and a real allocation before picking it.
    if (initialize) {
        auto ctx = ggml_backend_dev_init(best, nullptr);
        if (!ctx) return 1;
        auto buffer = ggml_backend_alloc_buffer(ctx, 4096);
        if (!buffer) {
            ggml_backend_free(ctx);
            return 1;
        }
        ggml_backend_buffer_clear(buffer, 0);
        ggml_backend_synchronize(ctx);
        ggml_backend_buffer_free(buffer);
        ggml_backend_free(ctx);
    }
    ggml_backend_dev_props props{};
    ggml_backend_dev_get_props(best, &props);
    std::printf("%s\t%zu\t%zu\t%s\t%s\n", props.name, available, total,
                props.device_id ? props.device_id : "", props.description);
    return 0;
}

extern "C" int gt_gguf_main(int argc, char **argv) {
    try {
        if (argc == 3 && std::strcmp(argv[1], "--probe") == 0)
            return probe(argv[2], true);
        if (argc == 2 && std::strcmp(argv[1], "--memory") == 0)
            return probe("Vulkan", false);
        if (argc >= 2 && std::strcmp(argv[1], "--cover") == 0)
            return gt_cover_main(argc, argv);
        if (argc >= 2 && std::strcmp(argv[1], "--sa3") == 0)
            return gt_sa3_main(argc, argv);
        if (argc >= 2 && std::strcmp(argv[1], "--ace-lm") == 0)
            return gt_ace::lm_main(argc - 1, argv + 1);
        if (argc >= 2 && std::strcmp(argv[1], "--ace-synth") == 0)
            return gt_ace::synth_main(argc - 1, argv + 1);
        if (argc >= 2 && std::strcmp(argv[1], "--ace-understand") == 0)
            return gt_ace::understand_main(argc - 1, argv + 1);
        return mm_synth_main(argc, argv);
    } catch (const std::exception &e) {
        std::fprintf(stderr, "GGUF error: %s\n", e.what());
        return 1;
    }
}
