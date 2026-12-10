# Instruções para agentes

- Antes de editar, leia [STATUS.md](STATUS.md), [ROADMAP.md](ROADMAP.md) e [ARCHITECTURE.md](ARCHITECTURE.md). Consulte também o arquivo local `DECISIONS.md` quando estiver disponível. Use a [especificação da V1](docs/AI-RUST-IsiX-Plugin.md) para resolver dúvidas de escopo.
- Trabalhe na Etapa 1. O marco é série DICOM → inferência Rust local → DICOM SEG → importação no IsiX.
- Preserve as cópias em `Dependencies/upstream/`. Aplique adaptações na cópia de build e registre-as no projeto.
- Use o SDK real e o catálogo real do motor. Confirme capacidades e formato antes de adicionar modelos, opções ou APIs.
- A inferência recebe arquivos existentes em modo somente leitura. Use exames sintéticos ou anonimizados nos testes. Mantenha pesos, exames, caminhos com dados clínicos e artefatos de build fora do Git e dos logs.
- Exija correspondência física entre os cortes e a saída do motor antes de importar. Confirme orientação, lateralidade, UIDs e backend efetivo. Preserve a identidade da série selecionada no início da tarefa.
- Após cada mudança relevante, atualize `STATUS.md` com o que foi executado e o que falta. Registre novas decisões no arquivo local `DECISIONS.md` quando disponível. Atualize os demais guias quando a arquitetura ou o roteiro mudarem.
