# Set variabel
container_name="pgsql"
username="admin" #CHANGE THIS
database_name="database" #CHANGE THIS
password="password" #CHANGE THIS

# Mendapatkan timestamp
timestamp=$(date +%Y%m%d_%H%M%S)

docker exec -it -e PGPASSWORD=$password $container_name pg_dump -U $username -d $database_name > backup_data/${database_name}_${timestamp}.sql