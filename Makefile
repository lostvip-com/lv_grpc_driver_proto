.PHONY: gen-all lint breaking

# 统一走 buf 生成（与 buf.gen.yaml 一致，避免裸 protoc 双路径漂移）
gen-all:
	buf generate

lint:
	buf lint

# 对比上一个 tag，检查协议破坏性变更
breaking:
	buf breaking --against ".git#tag=v1.6.0"
