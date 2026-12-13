# Neb Shader V2 · Créer un effet en français

## Utiliser un petit modèle local

Chercher **Neb Local** dans les workflows. Text Lite utilise Gemma 3 4B par défaut, sans SAM et sans transmettre d'image. Vision SAM associe Qwen3-VL 4B au suivi SAM 3.1. Les deux exemples utilisent Ollama et permettent de remplacer le modèle.

1. Démarrer le serveur de son choix et y charger un modèle d'instructions. Avec Ollama, vérifier les noms exacts avec `ollama list`.
2. Dans **Neb • Local LLM**, choisir Ollama, LM Studio, llama.cpp ou un serveur local compatible OpenAI. Le port 0 sélectionne respectivement 11434, 1234, 8080 ou 8000 sur 127.0.0.1. Un autre numéro remplace cette valeur.
3. Renseigner **model_id** avec le nom exact. Un champ vide permet de sélectionner le seul modèle disponible. Si plusieurs sont détectés, le message indique les noms. Augmenter **refresh** pour relire la liste.
4. Choisir **Text only** pour un modèle texte ou **Vision** avec un modèle multimodal et au moins une image dans Director. En mode texte, le modèle ne reçoit aucune image, même si des images sont connectées pour l’aperçu ou le suivi.
5. Garder **compact_prompt** activé sur un petit modèle. Il réduit la quantité de texte en retirant les références GLSL. Les consignes courtes aident les petits modèles. **release_ollama** demande le déchargement du modèle après chaque réponse. Décocher cette option si le serveur est partagé ou pour enchaîner les essais.

Le petit modèle réduit les besoins de génération du code. Le rendu reste prévu pour Vulkan et NVENC sur NVIDIA. Les serveurs locaux doivent être accessibles depuis la machine qui exécute ComfyUI. Les nœuds ne téléchargent aucun modèle.

## Ouvrir un workflow

Dans ComfyUI, chercher **Neb V2** dans les workflows ou glisser le fichier JSON sur le canevas. Si les nœuds sont absents au premier lancement, redémarrer ComfyUI puis actualiser la page. Pour réinstaller le pack, placer ComfyUI-NebShader dans custom_nodes et copier Neb_disc.mp4 dans input. Les modèles et FFmpeg restent externes. Le README détaille les prérequis, le suivi et les commandes de la première version.

| Workflow | Usage |
| --- | --- |
| Neb V2 - Qwen Vision | Créer un effet à partir d’une description française et de zéro à quatre images du plan. |
| Neb V2 - Codex Library | Lire un shader local, modifier son code et rendre sans charger Qwen. |
| Neb Shader - SAM 3.1 | Utiliser les six effets prédéfinis de la V1. |

## Du plan au rendu

1. **Vidéo originale** accepte un fichier local. Le clip fourni montre un disque rouge mobile. Pour une autre vidéo, sélectionner un plan SDR à cadence constante, en pixels carrés et sans rotation. Éviter les longs clips, les images de suivi occupent la RAM.
2. **Cible à suivre** décrit ce que SAM doit isoler. Remplacer « red circle » par un groupe nominal en anglais, par exemple « denim jacket ». Le nœud de sélection réunit les sujets par défaut. Les indices commencent à 0. Inverser le masque pour traiter le décor. Pour un masque externe, remplacer la liaison MASK du calque. Sans masque, l’effet couvre l’image.
3. **Direction artistique** indique l’aspect recherché. Exemple proposé pour une veste, « Conserve les plis et la lumière de la veste. Ajoute des reflets nacrés qui passent du bleu pétrole au cuivre en trois secondes. » Le réglage frames choisit combien d’images réduites sont jointes au texte. Zéro envoie uniquement le texte.
4. **Génération** produit du GLSL et tente une compilation Vulkan. En cas d’erreur, le modèle reçoit le diagnostic pour nouvelle tentative, deux fois par défaut. Changer la graine pour obtenir une variante. Un code valide peut donner un résultat visuel décevant.
5. **Éditeur** vide reprend le code en entrée. Pour une correction manuelle, copier le code affiché dans l’éditeur et le modifier. Pour demander une révision à Qwen, connecter le texte d’un autre éditeur ou la sortie d’une bibliothèque à previous sur Director. Éviter une boucle avec la sortie du même générateur.
6. **Aperçu** traite quelques images réparties sur le plan, dans la définition de suivi. Régler fps sur la cadence source pour les effets animés. La densité des effets calculés en pixels peut changer à l’export. Désactiver le nœud Export avec Ctrl+M avant de lancer un aperçu seul. Les workflows fournis calculent les deux par défaut.
7. **Export** relit la vidéo originale et utilise sa cadence exacte. Le MP4 HEVC Main 10 est enregistré sous NebShader dans le dossier de sortie ComfyUI. Les pistes audio compatibles sont copiées. Le passage par un masque brut temporaire consomme deux octets par pixel de masque par image et par calque masqué.
8. **Empilement** accepte huit calques. Relier la sortie d’un Stack à previous sur le suivant. Relier le dernier aux deux sorties de rendu. Chaque calque reçoit un GLSL, une intensité et un masque facultatif. Les masques partagent une texture, ce qui réduit la précision verticale quand plusieurs sont utilisés.

## Bibliothèque et Codex

Le dossier partagé est **ComfyUI/custom_nodes/ComfyUI-NebShader/library**. Choisir Load et saisir le nom sans extension, par exemple Iris ou GoldRipple. Une modification du fichier change son empreinte au prochain lancement. Pour enregistrer une création, ajouter Library en mode Save new, fournir un nouveau nom simple et relier glsl à la sortie du générateur ou de l’éditeur. Un fichier différent portant le même nom est protégé.

Depuis cette discussion, demander par exemple « Crée un shader VerreFume dans la bibliothèque NebShader, avec des reflets fins ». Après création, choisir VerreFume et lancer. Cette passerelle repose sur les fichiers locaux. Elle n’ouvre aucune connexion permanente à la conversation.

Un fichier contient le corps d’une fonction GLSL retournant un vec3. Exemples de variables disponibles :

| Expression | Signification |
| --- | --- |
| src | Couleur RVB après les calques précédents |
| uv, size, t | Coordonnées normalisées depuis le coin supérieur gauche, dimensions en pixels et temps en secondes |
| mask, maskAt(uv) | Couverture locale et échantillonnage du masque du calque |
| sampleAt(uv) | Échantillonnage de la source originale |
| noise2(uv), luma(src) | Bruit spatial et luminance approximative |

```glsl
float wave = 0.5 + 0.5 * sin(18.0 * uv.y - 2.0 * t);
vec3 tint = mix(vec3(0.06,0.22,0.55),vec3(0.95,0.44,0.13),wave);
return mix(src, tint * (0.25 + luma(src)), 0.7);
```

Le moteur applique déjà le masque et l’intensité. Les directives, les boucles, les tableaux, les blocs et les accès directs aux textures sont exclus. Utiliser des shaders de confiance. La validation est un contrôle de compilation et de syntaxe, elle ne garantit pas le coût GPU. Le suivi limite la zone affectée. Il ne reconstruit pas les coordonnées 3D d’un vêtement ou d’une surface.

## Modèle et confidentialité

Qwen local utilise 127.0.0.1 sur le port 9932. Le pack recherche le modèle standard Unsloth et son projecteur dans D:\Qwen4-35B-A3B. La variable NEB_QWEN_DIR permet de déplacer cette arborescence. Auto_start démarre le serveur si nécessaire après déchargement des modèles ComfyUI. Release_after arrête seulement le processus démarré par le nœud pendant cet appel. Un serveur préexistant est conservé et continue d’occuper de la VRAM. Sur la 5090, garder les deux options activées et éviter les autres charges GPU simultanées. Le premier démarrage peut être long. Le journal est dans %TEMP%/neb_qwen.log.

Le mode optionnel Compatible API (env) envoie au service configuré le texte, les références et les images choisies. Des frais peuvent s’appliquer. Définir NEB_API_URL pour la base HTTPS terminée par /v1, NEB_API_MODEL pour le modèle et NEB_API_KEY pour la clé dans l’environnement de ComfyUI avant son lancement. Le service doit accepter Chat Completions et les images si frames est positif. Aucune clé ne figure dans les workflows. Ce mode distant n’a pas été testé.

Les 25 modules de [Shader Skills](https://github.com/gokayfem/shader-skills/tree/b57fd269565ac76c9a53acea7cf9fced1c74ba43/skills/shader-art-coding/glsl) servent de références par recherche lexicale. Voir reference/LICENSE. Les fonctions trouvées inspirent le générateur et ne sont pas automatiquement liées au shader.

