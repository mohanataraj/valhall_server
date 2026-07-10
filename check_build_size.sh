cd ~/data

# Human readable sizes
du -sh *

# Size of the Valhalla graph only
du -sh valhalla_tiles

# Number of tiles
find valhalla_tiles -type f | wc -l

# Size of the tar archive
du -sh valhalla_tiles.tar

# Total size
du -sh .

jq '.mjolnir, .loki, .thor, .meili' data/valhalla.json


free -h


ps aux | grep valhalla
