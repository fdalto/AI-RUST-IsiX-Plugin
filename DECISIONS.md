# Decisões técnicas

| Decisão | Justificativa |
| --- | --- |
| Bundle Swift e um subprocesso Rust por tarefa | Usa o SDK para acesso à série e à base do IsiX. Mantém a inferência fora do processo do visualizador e permite cancelar o trabalho. |
| Um modelo inicial, `total_fast`, com GPU ou CPU explícitos | Corresponde ao catálogo RDS e permite registrar o backend efetivo no primeiro marco. |
| Pesos provisionados separadamente | A inferência depende de um cache preparado previamente. O provisionamento usa o conversor Rust existente e gera checksums locais. |
| Manifesto com caminhos de origem e UIDs | Evita copiar volumes, misturar fases e vincular a saída ao estudo que o usuário abrir depois. |
| Grade regular de TC clássica, verificada corte a corte | O RDS pode ordenar, descartar cortes ou usar espaçamento mediano. A exportação exige correspondência com as coordenadas físicas originais. |
| Reutilizar o exportador SEG do RDS com patch local | Aproveita o escritor binário existente. A leitura direta do mapa multirrótulo evita uma máscara volumétrica densa por classe e o patch inclui a origem de cada quadro. |
| Importar pela API do SDK | Usa a base do IsiX para registrar o objeto derivado no estudo original. A visualização da máscara depende do comportamento do host instalado. |
| Guardar SEG e metadados antes de importar | Permite verificar ou carregar manualmente o resultado mesmo se a indexação do IsiX falhar. A pasta de trabalho do caso é escolhida pelo usuário e os originais ficam somente leitura. |
| Série de revisão colorida pela API de séries derivadas | Oferece visualização como segunda série usando a API pública do SDK. O DICOM SEG permanece disponível para controlar segmentos no painel nativo. |
| Gravar a revisão em lotes e abrir após a indexação | Atende TCs acima do antigo limite do volume RGBA, reduz o pico de memória no plugin e dispensa a seleção manual de arquivo para a revisão colorida. |
| Preservar os campos de identificação de origem no SEG | O indexador do IsiX verifica o UID do estudo e a chave de paciente, que pode incluir a data de nascimento. Valores genéricos podem criar outra linha de estudo mesmo com o UID correto. |
| Copiar a pasta do SEG para o seletor nativo | O SDK público do IsiX não expõe o painel Superfícies SEG nem a pasta inicial do seletor. O botão entrega o caminho ao usuário para uso com ⌘⇧G. |
| Percorrer os planos do SEG por posição | O painel Superfícies SEG do IsiX monta a grade pela primeira aparição de cada plano. Intercalar os segmentos por corte preserva a ordem física e mantém máscara, posição e referência SOP no mesmo quadro. |
| Expor o modelo CT `total` de 1,5 mm | Usa os cinco submodelos de alta resolução confirmados no catálogo do RDS, com pesos provisionados separadamente e suporte explícito aos mesmos backends. |
| Exibir a etapa e o bloco em andamento | A inferência de 1,5 mm executa cinco submodelos e pode ocupar o GPU por vários minutos. O painel recebe contadores do RDS sem registrar metadados DICOM nem caminhos de exames. |
| Sugerir regiões e permitir confirmação manual | Os nomes dos protocolos variam. Descrições ambíguas usam Completo. A seleção por classe deriva as redes necessárias do catálogo do RDS, sem alterar sobreposição, pesos ou grade dos modelos. |
| Expor 24 modelos CT em três categorias | O catálogo do adaptador conecta ao RDS fixado as tarefas de abdome / pelve, coluna e anatomia geral com pesos Apache-2.0 ou NVIDIA Open Model License. O painel lê esse catálogo e usa provisionamento explícito por modelo. |
| Restringir perfis regionais aos modelos Total | Os modelos especializados, MONAI, CT-FM e VISTA-3D mantêm suas classes próprias. O manifesto usa Completo nesses casos, e o motor aplica essa regra antes de inferir. |
| Completar a seleção prioritária de TC | A versão 1.6 acrescenta as tarefas de vísceras torácicas e crânio e provisiona as duas redes do Lungmask de lobos. Modelos de RM requerem uma série de RM e validação própria. |
| Publicar o AI-RUST-IsiX-Plugin no grupo Outros | O nome aparece no menu e no painel. A categoria `.other` do SDK mantém o comando dependente de um visualizador ativo. O identificador e a identidade do bundle preservam a atualização, e o diretório de suporte existente preserva pesos e resultados. |
