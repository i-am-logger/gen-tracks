// Both cover models use Qwen text encoders. Omit unused vocabularies (over
// 20 MiB in the release executable) and fail explicitly on any other encoder.
#include <stdexcept>
#include "tokenizers/vocab/vocab.h"
#include "tokenizers/vocab/qwen_merges.hpp"

std::string load_qwen2_merges() {
    return {reinterpret_cast<const char *>(qwen2_merges_utf8_c_str), sizeof(qwen2_merges_utf8_c_str)};
}

[[noreturn]] static std::string unsupported() {
    throw std::runtime_error("This artwork encoder is not in the Gen Tracks catalog.");
}

std::string load_clip_merges() { return unsupported(); }
std::string load_mistral_merges() { return unsupported(); }
std::string load_mistral_vocab_json() { return unsupported(); }
std::string load_t5_tokenizer_json() { return unsupported(); }
std::string load_umt5_tokenizer_json() { return unsupported(); }
std::string load_gemma_merges() { return unsupported(); }
std::string load_gemma_vocab_json() { return unsupported(); }
