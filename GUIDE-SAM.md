# Neb Shader pour ComfyUI

Appliquer un effet sur un sujet suivi par SAM 3.1 ou sur un masque fourni par un autre nœud. L’export relit la vidéo originale. Les images réduites servent uniquement au suivi.

## Premier essai

1. Copier le dossier ComfyUI-NebShader dans ComfyUI/custom_nodes. Redémarrer le serveur ComfyUI et actualiser la page.
2. Placer le fichier de test Neb_disc.mp4 dans ComfyUI/input et ouvrir le JSON du dossier example_workflows.
3. Exécuter le workflow. Le disque rouge devient gris et le fond reste bleu. Le fichier se trouve dans le sous-dossier NebShader de la sortie ComfyUI.
4. Choisir son plan dans Load Video. Remplacer « red circle » par une description courte en anglais, par exemple « yellow jacket ». Choisir Mask preview pour examiner le résultat de la segmentation.
5. Pour choisir un sujet parmi plusieurs, ouvrir la prévisualisation native SAM3_TrackPreview en la reliant à track_data, puis saisir un ou plusieurs indices dans le nœud 05. Les indices commencent à zéro. Un champ vide réunit tous les sujets.
6. Sélectionner l’effet et relancer. ComfyUI peut réutiliser le suivi en cache si ses entrées sont inchangées.

## Contrôles

- **Tracking Frames** réduit le grand côté à 768 px par défaut. Les images RGB du suivi sont stockées en RAM. Travailler plan par plan sur les longues vidéos. À 768 × 432, 300 images occupent environ 1,2 Go avant les masques.
- **Run SAM3 Video Track** relance la détection toutes les cinq images par défaut dans cet exemple. Réduire detect_interval pour les nouvelles entrées dans le champ. Réduire detection_threshold si la cible manque. Une occultation peut provoquer un changement d’identité.
- **Refine Mask** ajuste le contour en pixels du masque. Une valeur négative de grow_px rétracte la zone. feather_px adoucit le bord. invert applique l’effet à l’arrière-plan.
- **Shader Export** propose Cel shading, Neon, Monochrome, Pixel art, Thermal et Warm film. strength varie de 0 à 1. Mask preview exporte le masque en niveaux de gris. Un CQ plus petit augmente généralement la qualité et la taille. P4 constitue le réglage de départ.
- Pour employer un masque externe, brancher un MASK sur Refine Mask ou sur l’export. Fournir une image fixe ou exactement une par image source, de mêmes proportions. Débrancher le masque de l’export pour traiter tout le cadre.
- L’entrée VIDEO doit venir directement de Load Video. Le port VIDEO de sortie pointe vers le fichier produit. Le port report fournit son chemin et les informations d’export. Selon le navigateur, la lecture HEVC peut nécessiter un lecteur externe.

## Environnement et limites

Testé sous Windows avec ComfyUI 0.48.0, une RTX 5090, les nœuds natifs SAM3, le checkpoint models/checkpoints/sam3.1_multiplex_fp16.safetensors, PyAV, OpenCV, PyTorch et NumPy. Le checkpoint n’est pas inclus. FFmpeg et ffprobe doivent être dans le PATH, avec Vulkan Video, libplacebo, CUDA et hevc_nvenc. Aucun service en ligne.

Le rendu utilise le premier périphérique Vulkan et le premier GPU CUDA. Le masque transite par un fichier brut 16 bits temporaire automatiquement supprimé. Prévoir deux octets par pixel de masque par image. Le moteur combine les deux flux en RGBA flottant, puis transmet du P010 à NVENC. Sortie MP4 HEVC Main 10 4:2:0, avec copie des pistes audio compatibles et vérification des horodatages. La vidéo est réencodée. Une source 8 bits ne gagne pas de détail. Les sous-titres ne sont pas repris.

Destiné aux clips SDR à cadence constante, pixels carrés et dimensions paires. Le moteur refuse les entrées HDR identifiées PQ ou HLG, les rotations déclarées et les découpes virtuelles. Si FFmpeg refuse une piste audio, choisir un MP4 avec audio compatible. Le suivi SAM et la création du masque s’ajoutent au temps de rendu.

## Origine

Adaptation du shader coast-styles.glsl de [Başak Özsoy](https://github.com/basakozsoy/video-edit-shaders), avec [Shader Skills](https://github.com/gokayfem/shader-skills). Licence MIT dans LICENSE.txt. [SAM 3.1 de Meta](https://github.com/facebookresearch/sam3/blob/main/RELEASE_SAM3p1.md) est utilisé via les nœuds natifs de ComfyUI.

