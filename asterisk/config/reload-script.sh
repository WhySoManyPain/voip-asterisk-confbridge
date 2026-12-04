#!/bin/bash

docker exec voip-asterisk asterisk -rx "pjsip reload"
docker exec voip-asterisk asterisk -rx "dialplan reload"
docker exec voip-asterisk asterisk -rx "module reload res_rtp_asterisk.so"
docker exec voip-asterisk asterisk -rx "moh reload"

docker exec voip-asterisk asterisk -rx "module reload app_confbridge.so"
sudo docker exec voip-asterisk asterisk -rx "channel request hangup all"
sudo docker exec voip-asterisk asterisk -rx "dialplan reload"
sudo docker exec voip-asterisk asterisk -rx "module reload app_confbridge.so"
sudo docker exec voip-asterisk asterisk -rx "dialplan show 8000@internal"

echo "aktualizace probehla"
