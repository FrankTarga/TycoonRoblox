# Mundo 2 — Mares e Céus Pré-históricos (plano)

Status: **plano para aprovação**, nada construído ainda. Textos dentro do jogo ficam em inglês.

## Ideia em uma frase
Depois da Volcanic Ridge (área 4) aparece um **portal**. Ele leva a uma ilha nova, com **4 áreas de escavação** e **28 espécies novas de répteis marinhos, pterossauros e predadores do mar**, sem resetar nada do Mundo 1. Plot, jaula e dinossauros continuam seus.

## Como o jogador entra
- O portal fica na Volcanic Ridge. Para usar: **ter desbloqueado as 4 áreas do Mundo 1** e **nível 40**.
- Cada área nova tem nível e preço próprios (tabela abaixo), como as do Mundo 1.
- O menu de teletransporte ganha uma segunda aba **"World 2"**. Do Mundo 2 o jogador volta ao plot pelo mesmo portal do plot de hoje.

## As 4 áreas e as 28 espécies
Padrão de raridade igual ao do Mundo 1 (a área 4 do Mundo 2 termina num Mythic, como o T-Rex).

| Área | Nível / preço | Espécies (C comum, U incomum, R raro, E épico, L lendário, M mítico) |
|---|---|---|
| **5 · Coral Lagoon** (lagoa rasa e praia) | Lv 40 · $500k | Nothosaurus C · Placodus C · Pterodactylus C · Ichthyosaurus U · Rhamphorhynchus U · Archelon R · Plesiosaurus E |
| **6 · Skyreach Cliffs** (falésias e vento) | Lv 50 · $1,5M | Dimorphodon C · Tapejara C · Nyctosaurus U · Anhanguera U · Tropeognathus R · Hesperornis R · Hatzegopteryx E |
| **7 · Abyssal Trench** (mar profundo) | Lv 60 · $4M | Ophthalmosaurus C · Xiphactinus U · Metriorhynchus U · Dunkleosteus R · Elasmosaurus R · Shonisaurus E · Kronosaurus L |
| **8 · Leviathan's Reach** (domínio dos predadores) | Lv 70 · $10M | Platecarpus U · Tylosaurus R · Liopleurodon E · Basilosaurus E · Deinosuchus L · Quetzalcoatlus L · **Megalodon M** |

Mosasaurus e Pteranodon continuam na Volcanic Ridge do Mundo 1 (não se repetem aqui).

Fósseis (uma peça por espécie, como hoje): Nothosaurus Jaw, Placodus Tooth Plate, Pterodactylus Wing Finger, Ichthyosaurus Paddle, Rhamphorhynchus Tail Vane, Archelon Shell Plate, Plesiosaurus Neck Vertebra · Dimorphodon Beak, Tapejara Crest, Nyctosaurus Crest, Anhanguera Jaw Tip, Tropeognathus Keel, Hesperornis Toothed Beak, Hatzegopteryx Skull · Ophthalmosaurus Eye Ring, Xiphactinus Fang, Metriorhynchus Flipper, Dunkleosteus Armor Plate, Elasmosaurus Neck Bone, Shonisaurus Rib, Kronosaurus Jaw · Platecarpus Paddle, Tylosaurus Snout, Liopleurodon Tooth, Basilosaurus Vertebra, Deinosuchus Scute, Quetzalcoatlus Wing Bone, Megalodon Tooth.

## Economia (valores iniciais, a ajustar jogando)
- Renda base por área: **90 · 140 · 210 · 320**, multiplicada por raridade (C×1, U×1,5, R×2,3, E×3,5, L×6, M×10). Assim cada raridade rende mais que a mesma raridade do Mundo 1 e o Megalodon rende cerca de 3 200 (o T-Rex rende 250).
- Pesos de queda: mesma regra de hoje (comuns caem mais, cada área traz no máximo 6% da anterior).
- Valor dos fósseis segue a mesma proporção por raridade.
- Jaula: **2 níveis novos (18 e 21 vagas)**, para dar onde gastar o dinheiro do Mundo 2.
- Missões: 4 NPCs novos (um por área), 5 missões cada, com recompensas na escala do Mundo 2.

## O que muda no código (resumo)
1. **Configs**: `ZoneConfig` (4 zonas novas), `DinosaurConfig` (28), `FossilConfig` (28), `AlbumConfig`, `QuestConfig` + `NpcConfig` (4 NPCs), `EconomyConfig`, `CageConfig` (2 níveis), `DinoModels` (tamanho de cada modelo).
2. **Acesso**: portal na Volcanic Ridge, aba "World 2" no `TeleportController`, `TravelService` (chegada de cada área), `UnlockService` (consoles de desbloqueio), requisito de nível e de áreas.
3. **Interface**: `IndexController` (cores e grupos do Mundo 2), `HUDController`, `NpcController`.
4. **Mapa**: ilha nova longe do Mundo 1, 4 áreas com montinhos de escavação, cenário de mar/céu e o retorno ao plot (`MapBuild`).
5. **Modelos 3D**: 28 dinossauros (gerados com `generate_mesh`, mesmo padrão do Mundo 1) e 28 fósseis sujos (`FossilAssets`), mais 4 NPCs.
6. **Testes**: o teste de elenco (`Expansion.spec`) passa a cobrir os dois mundos.

## Pontos de atenção
- **Onde moram os animais marinhos na jaula?** Hoje a jaula é de terra firme. Na primeira versão eles ficam "na praia" dentro da mesma jaula (modelo apoiado no chão). Uma jaula com piscina é uma melhoria futura.
- **Pterossauros voando**: na jaula ficam pousados (asas fechadas).
- **Custo dos modelos**: 28 gerações de `generate_mesh` (demoram e gastam créditos). Dá para gerar em lotes por área.
- **Jogadores antigos**: nada do Mundo 1 muda. Quem já chegou ao fim ganha o portal ao atender os requisitos.

## Ordem sugerida de construção
1. **Base de dados** (configs, economia, missões, acesso, testes) — sem depender de modelos 3D.
2. **Mapa** da ilha e das 4 áreas.
3. **Modelos 3D** dos 28 dinossauros e fósseis, uma área por vez (5, 6, 7, 8).
4. Ajuste fino jogando: preços, níveis e tempo de cada área.
