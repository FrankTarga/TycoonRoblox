# 🦖 Dinosaur Fossil Tycoon

Tycoon para **Roblox** escrito em **Luau** (tipado) e sincronizado com o Studio via **Rojo**.
Você escava fósseis, limpa, extrai o DNA, choca ovos e coleciona dinossauros que geram renda passiva.

> Texto dentro do jogo é em inglês. Documentação e comentários do projeto, em português.

<!-- Adicione aqui um print ou GIF do jogo: docs/screenshot.png -->

## Loop do jogo

```
Escavar monte de terra  →  Limpar o fóssil (minigame de pincel)  →  Extrator de DNA
        →  Ovo  →  Chocar  →  Dinossauro na jaula (renda passiva)  →  Upgrades e novas áreas
```

- Cada espécie tem exatamente **uma peça de fóssil**.
- Raridades: Common, Uncommon, Rare, Epic, Legendary, Mythic.
- Variantes de tamanho e skin (Colossal e Prismatic têm 1% de chance cada).

## Mundos e áreas

**Mundo 1**

| Área | Nível | Custo |
|---|---|---|
| Beginner Excavation Site | 1 | grátis |
| Desert Canyon | 8 | $15k |
| Frozen Tundra | 20 | $75k |
| Volcanic Ridge | 32 | $250k |

Cada área só dropa as suas próprias espécies. Volcanic Ridge é a única com T-Rex, Carnotaurus, Giganotosaurus, Mosasaurus e Pteranodon.

**Mundo 2** (em desenvolvimento): acesso por um portal em Volcanic Ridge, exige todas as áreas do Mundo 1 e nível 40.

| Área | Nível | Custo |
|---|---|---|
| Coral Lagoon | 40 | $1M |
| Skyreach Cliffs | 50 | $4M |
| Abyssal Trench | 60 | $10M |
| Leviathan's Reach | 70 | $25M |

São 28 espécies marinhas, voadoras e predadoras. O Megalodon é o Mythic mais raro.
Valores conforme `ZoneConfig.lua`. Veja o plano em [`WORLD2_PLAN.md`](WORLD2_PLAN.md).

## Sistemas implementados

- **Escavação:** montes por zona, animação de pá via IK, níveis de pá.
- **Limpeza:** minigame de pincel; fósseis viram Tools na mochila.
- **Extrator de DNA:** dois slots, gera ovos.
- **Ovos e chocagem:** tempo por tamanho e raridade, ciclo dia/noite (choca 8x mais rápido à noite), máximo de 6 ovos.
- **Jaulas:** uma por terreno, 4 níveis (6/9/12/15 vagas), skins, renda com teto.
- **Índice de dinos e Álbum de variantes**, com badges de maestria por espécie.
- **Merge Station:** 3 dinos da mesma espécie viram 1, com probabilidades.
- **Missões:** cadeias de 5 missões por NPC, com multiplicador por cadeia concluída.
- **Chefes:** um por NPC, arena privada, avisos de esquiva.
- **Entrega de fósseis** (missão secundária), **Dino Trader** e **Fossil Buyer** (venda com filtros e favoritos).
- **Lojas, viagem, portões de zona e desbloqueio de áreas.**
- **Social:** troca entre jogadores, visitas, amigos e leaderboards.
- **Eventos, anúncios de grandes achados e tutorial** guiado por dados.
- **Persistência:** `DataService` com `UpdateAsync`, session lock e migração de dados; salva em `PlayerRemoving` e `BindToClose`.
- **Terrenos privados:** 4 plots, um por jogador.
- **UI criada por código** (`UIKit.lua`), com layout para celular em telas com menos de 500 px de altura.

## Estrutura

```
default.project.json        Mapeamento do Rojo
CLAUDE.md                   Regras e contexto do projeto
WORLD2_PLAN.md              Plano do Mundo 2
src/
├── shared/   → ReplicatedStorage
│   ├── Remotes.lua
│   ├── Configurations/     20 configs (Dinosaur, Zone, Economy, Cage, Quest, ...)
│   ├── Modules/            DinoModels, ItemUtils, Types, ...
│   └── Tests/              22 specs + TestFramework
├── server/   → ServerScriptService
│   ├── Main.server.lua     Bootstrap: remotes, serviços, entrada/saída de jogadores
│   ├── TestRunner.server.lua
│   ├── Services/           ~33 serviços (Data, Egg, Cage, Quest, Boss, Trade, ...)
│   └── MapBuild/           Construtores do mapa (Terrain, Plaza, Zones, World2, ...)
├── client/   → StarterPlayerScripts
│   ├── Main.client.lua
│   ├── Controllers/        ~38 controllers (HUD, Egg, Index, Merge, Sell, ...)
│   └── UI/                 UIKit.lua, PlayerState.lua
└── gui/      → StarterGui  (vazio)
```

## Como rodar

Pré-requisitos: [Roblox Studio](https://create.roblox.com/) e [Rojo](https://rojo.space/).

1. Clone o repositório.
2. Na pasta do projeto, rode `rojo serve`.
3. No Studio, abra o place e conecte pelo plugin do Rojo.
4. Em **Game Settings → Players**, defina **Max Players = 4** (um terreno por jogador).
5. Dê Play. Os testes rodam sozinhos ao iniciar e mostram o resultado no Output.

Dica de teste: no Studio, defina o atributo `FreshSave = true` no Workspace para jogar com um jogador novo sem tocar no save real.

> **Assets fora do Git:** modelos de dinossauros, NPCs, ovos e pás ficam apenas no arquivo do place (Roblox), não neste repositório. O mapa é montado pelos scripts de `MapBuild/` rodados no Studio.

## Testes

Framework próprio (`TestFramework.lua`) com 22 specs em `src/shared/Tests`, executados pelo `TestRunner.server.lua` ao dar Play. Novos specs são escritos apenas para save/migração, itens e recompensas pagas.

## Roadmap

- [ ] Validar o Mundo 2 dentro do jogo (mapa, modelos, preços e níveis)
- [ ] Teste com 2 jogadores
- [ ] Save/restore com acesso à API ativado
- [ ] UI no celular e jaula cheia no celular (cada dino tem ~8–25k triângulos)
- [ ] Criar os badges de maestria (IDs ainda zerados)

## Licença

Defina uma licença (por exemplo MIT) e adicione o arquivo `LICENSE`.
