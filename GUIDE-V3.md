# Petit NebShader V3

## Premier rendu

1. Installe les dépendances du [README](README.md#install) dans le Python de ComfyUI. Copie `example_workflows/Neb_disc.mp4` dans le dossier input de ComfyUI pour utiliser la démo.
2. Redémarre ComfyUI et recharge la page. Ouvre [Neb V3 - Gallery](example_workflows/Neb%20V3%20-%20Gallery.json).
3. Dans **Neb V3 • Gallery**, clique sur **Browse gallery**. Cherche un nom ou filtre par famille. Clique sur la vignette pour enregistrer le choix dans le workflow. La liste déroulante fonctionne aussi.
4. Pour tester uniquement l’aperçu, désactive Export et le PreviewAny qui affiche son rapport. Choisis la cadence d’aperçu dans Preview. L’export utilise celle du fichier vidéo.
5. Pour traiter ton clip, remplace la vidéo de démo dans Load Video. Les deux branches partagent les mêmes réglages. Les exports vont dans le sous-dossier NebShader de la sortie ComfyUI.

![Galerie dans ComfyUI](example_workflows/gallery-v3.png)

## Quel effet choisir ?

| Famille | Nombre | Utilisation |
| --- | ---: | --- |
| Video styles | 11 | Transforme les images du clip, par exemple Neon, Watercolor ou Risograph. |
| Local effects | 5 | Aurora, Autumn Tree, Flooded Square, Ringed Planet et Soap Bubble. Leur détection repose sur des hypothèses de couleur, de forme ou de cadrage propres aux plans d’origine. |
| Scenes | 30 | Génère une scène. À pleine intensité avec Mix, elle remplace le plan. Essaie Screen à 0,4 pour une superposition. |
| Multipass | 11 | Utilise des textures intermédiaires, un cache ou une simulation. Ouvre [Multipass](example_workflows/Neb%20V3%20-%20Multipass.json) pour tester Reaction Diffusion. |

Le bouton **43 live studies** ouvre le visualiseur WebGL d’origine. Il reprend les 41 scènes simples et multipasses, plus Forest LOD et Terrain LOD qui restent propres au navigateur. Les vignettes des effets vidéo utilisent des images synthétiques.

Pour limiter le mélange final à une zone, relie la sortie MASK de ton suivi SAM à **mask** sur Preview et Export. Prévois un masque fixe ou un masque par image du clip, au même format d’image. Le masque ne recadre pas les détecteurs des cinq effets locaux. Pour styliser un sujet arbitraire, commence par Video styles avec un masque SAM.

**speed** et **start_seconds** contrôlent l’horloge du shader. Les simulations avancent aussi par itérations. **simulation_steps** règle celles de Reaction Diffusion, Grass Contact, Duct Smoke et Tidal Inlet. Preview calcule les étapes intermédiaires nécessaires même si **stride** espace les aperçus. Chaque exécution démarre avec un état neuf. Duct Smoke utilise 28 itérations de Jacobi pour la pression. Des différences avec le visualiseur WebGL sont possibles.

## Modifier un rendu

- Sans modèle, laisse **instruction** vide. Dans **Tune**, essaie `{"saturation":0.55,"contrast":1.2}` dans **overrides**. La sortie texte affiche les paramètres disponibles. Les valeurs manuelles ont priorité.
- Avec [LLM](example_workflows/Neb%20V3%20-%20LLM.json), démarre un serveur local et sélectionne ton modèle dans **Local LLM**. La démo utilise Ollama avec Gemma 3 4B. Tune demande des réglages numériques, les vérifie et les borne. Il ne réécrit pas le graphe multipasse.
- Pour ajouter du code, ouvre [Functions](example_workflows/Neb%20V3%20-%20Functions.json). **Editor** fournit un corps de fonction GLSL à **finish**. Le pack résout les dépendances des fonctions reconnues. **Functions** permet d’en lire les définitions et d’en demander plusieurs dans **more**, séparées par des virgules.
- Pour générer cette finition, relie **Gallery → preset** et **Functions → source_with_dependencies** aux entrées **preset** et **functions** du Director V2. Branche sa sortie brief et ton modèle sur Generator. Envoie le GLSL généré à **finish**. Le modèle reçoit un extrait du rendu choisi et les fonctions demandées. Vérifie le code avant de l’utiliser. Cette voie requiert aussi la validation Vulkan V2.
- **Sources** donne accès aux 182 fichiers GLSL d’origine. Pour les modèles de code du dossier templates, la deuxième sortie ajoute les dépendances. Les fichiers de support, les passes individuelles et les fonctions ne constituent pas chacun un filtre autonome.

## Compatibilité

Le moteur V3 utilise OpenGL 4.5 dans un processus séparé et nécessite une session graphique. L’export passe par PyAV, une image RGB 16 bits par canal en mémoire partagée, le GPU et FFmpeg avec NVENC HEVC Main 10. Il y a des transferts CPU/GPU, sans JPEG intermédiaire. Les performances V2 ne s’appliquent pas à cette voie.

Choisis une vidéo SDR à cadence constante, commençant à zéro, de dimensions paires, sans rotation, avec pixels carrés et audio compatible MP4. L’export copie les pistes audio. Le proxy et les masques utilisent de la RAM. Pour les essais longs ou en 4K, commence par un extrait court. Les scènes seules peuvent être prévisualisées sans entrée IMAGE. L’export demande une vidéo de référence pour la taille, le temps et l’audio.

Les sources et versions sont indiquées dans le [README](README.md#credits). Le [manifeste](sources/manifest.json) associe chaque fichier à son chemin initial et son empreinte SHA-256.

