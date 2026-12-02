# Decisões do Vinicios — Engenheiro

Registro das escolhas e correções do Vinicios sobre interação, motion e implementação. Leia antes de propor comportamento ou construir. Cada entrada: data, projeto/tela, decisão, motivo (só o que ele disse — "não informado" quando ele não explicou) e como aplicar.

## 2026-12-02 · Agrofértil Digital — Programa de Fidelidade ("Como funciona")

- **Removidos da tela principal:** card de saldo (e com ele o contador animado de pontos) e o simulador com chips.
  - **Motivo:** não informado.
  - **Como aplicar:** não especifique motion para esses elementos; a moeda e o contador só voltam se a tela voltar a ter saldo.
- **Rodapé fixo com CTA "Ver produtos para troca" + "Meus pontos": não ficou bom.**
  - **Motivo:** não informado — confirme a direção antes de especificar o comportamento sticky.
- **Processo:** estados de carregamento e erro só no final, depois da tela principal aprovada.
- **Rodapé (2026-12-02):** removido por decisão dele. Não há CTA fixo nesta tela.
