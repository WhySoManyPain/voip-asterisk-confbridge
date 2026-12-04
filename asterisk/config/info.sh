!#/bin/bash 

aktualní vypis
sudo docker exec voip-asterisk asterisk -rx "confbridge list"

vypis 1001
sudo docker exec voip-asterisk asterisk -rx "confbridge list 1"

vypis 1002
sudo docker exec voip-asterisk asterisk -rx "confbridge list 1"
