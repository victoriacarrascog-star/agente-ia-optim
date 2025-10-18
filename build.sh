#!/bin/bash
# Script de construcción para Agente IA de Optimización de Código

set -e  # Salir si hay errores

echo "=================================================="
echo "Build Script - Agente IA de Optimización de Código"
echo "=================================================="
echo ""

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # Sin color

# Función para verificar requisitos
check_requirements() {
    echo "Verificando requisitos del sistema..."
    
    # Verificar Docker
    if ! command -v docker &> /dev/null; then
        echo -e "${RED}✗ Docker no está instalado${NC}"
        echo "Por favor instale Docker: https://docs.docker.com/get-docker/"
        exit 1
    else
        echo -e "${GREEN}✓ Docker instalado${NC}"
        docker --version
    fi
    
    # Verificar NVIDIA Docker (opcional)
    if command -v nvidia-smi &> /dev/null; then
        echo -e "${GREEN}✓ NVIDIA GPU detectada${NC}"
        
        # Verificar nvidia-container-toolkit
        if docker run --rm --gpus all nvidia/cuda:11.8.0-base-ubuntu22.04 nvidia-smi &> /dev/null; then
            echo -e "${GREEN}✓ NVIDIA Container Toolkit instalado${NC}"
            GPU_SUPPORT="true"
            
            # Verificar versión de CUDA
            echo "Información de GPU:"
            nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv
        else
            echo -e "${YELLOW}⚠ NVIDIA Container Toolkit no detectado${NC}"
            echo "Para soporte GPU, instale: https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/install-guide.html"
            GPU_SUPPORT="false"
        fi
    else
        echo -e "${YELLOW}⚠ No se detectó GPU NVIDIA${NC}"
        GPU_SUPPORT="false"
    fi
    
    echo ""
}

# Función para limpiar contenedores antiguos
cleanup_old() {
    echo "Limpiando instalaciones anteriores..."
    
    # Detener contenedor si existe
    if docker ps -a | grep -q "agente-optimizacion"; then
        echo "Deteniendo contenedor anterior..."
        docker stop agente-optimizacion 2>/dev/null || true
        docker rm agente-optimizacion 2>/dev/null || true
        echo -e "${GREEN}✓ Contenedor anterior eliminado${NC}"
    fi
    
    # Verificar si existe imagen anterior
    if docker images | grep -q "agente-optimizacion"; then
        echo "¿Desea eliminar la imagen anterior? (s/n)"
        read -r response
        if [[ "$response" == "s" ]]; then
            docker rmi agente-optimizacion 2>/dev/null || true
            echo -e "${GREEN}✓ Imagen anterior eliminada${NC}"
        fi
    fi
    
    echo ""
}

# Función para crear estructura de archivos
prepare_files() {
    echo "Preparando archivos necesarios..."
    
    # Verificar archivos requeridos con nombres correctos
    required_files=(
        "Dockerfile"
        "setup.sh"
        "web-interface-dash.py"
        "agent-ollama.py"
        "source-python-ollama.py"
        "source-javascript-ollama.py"
        "source-r-ollama.py"
    )
    
    missing_files=()
    for file in "${required_files[@]}"; do
        if [ ! -f "$file" ]; then
            missing_files+=("$file")
        fi
    done
    
    if [ ${#missing_files[@]} -ne 0 ]; then
        echo -e "${RED}✗ Archivos faltantes:${NC}"
        printf '%s\n' "${missing_files[@]}"
        echo ""
        echo "Por favor asegúrese de que todos los archivos estén presentes."
        exit 1
    else
        echo -e "${GREEN}✓ Todos los archivos requeridos presentes${NC}"
    fi
    
    # Verificar permisos de ejecución
    chmod +x setup.sh 2>/dev/null || true
    chmod +x build.sh 2>/dev/null || true
    
    echo ""
}

# Función para construir imagen
build_image() {
    echo "Construyendo imagen Docker..."
    echo "Esto puede tomar varios minutos (instalación de R, Node.js, Python libs, CUDA toolkit, etc.)..."
    echo ""
    
    # Construir con o sin caché
    echo "¿Desea usar caché de construcción? (s/n) [Por defecto: s]"
    read -r use_cache
    use_cache=${use_cache:-s}
    
    BUILD_ARGS=""
    if [[ "$GPU_SUPPORT" == "true" ]]; then
        BUILD_ARGS="--build-arg CUDA_SUPPORT=true"
    fi
    
    if [[ "$use_cache" == "n" ]]; then
        echo "Construyendo sin caché..."
        docker build --no-cache $BUILD_ARGS -t agente-optimizacion:latest -f Dockerfile .
    else
        echo "Construyendo con caché..."
        docker build $BUILD_ARGS -t agente-optimizacion:latest -f Dockerfile .
    fi
    
    if [ $? -eq 0 ]; then
        echo ""
        echo -e "${GREEN}✓ Imagen construida exitosamente${NC}"
        
        # Mostrar información de la imagen
        echo ""
        echo "Información de la imagen:"
        docker images agente-optimizacion:latest
        
        # Mostrar tamaño detallado
        echo ""
        echo "Tamaño de capas:"
        docker history agente-optimizacion:latest --human --format "table {{.CreatedBy}}\t{{.Size}}" | head -20
    else
        echo -e "${RED}✗ Error en la construcción${NC}"
        exit 1
    fi
    
    echo ""
}

# Función para crear volúmenes según dockerfile
create_volumes() {
    echo "Creando volúmenes Docker para persistencia..."
    
    # Volúmenes definidos consistentemente con el Dockerfile
    volumes=(
        "agente-ollama-models"
        "agente-knowledge"
        "agente-logs"
        "agente-r-libs"
        "agente-node-modules"
    )
    
    for volume_name in "${volumes[@]}"; do
        if ! docker volume ls | grep -q "$volume_name"; then
            docker volume create "$volume_name"
            echo -e "${GREEN}✓ Volumen $volume_name creado${NC}"
        else
            echo -e "${YELLOW}⚠ Volumen $volume_name ya existe${NC}"
        fi
    done
    
    echo ""
}

# Función para mostrar instrucciones
show_instructions() {
    echo "=================================================="
    echo -e "${GREEN}Construcción completada exitosamente${NC}"
    echo "=================================================="
    echo ""
    echo "Para ejecutar el contenedor:"
    echo ""
    
    # Comando base
    CMD="docker run -d \\"
    CMD+="\n    --name agente-optimizacion \\"
    CMD+="\n    -p 8050:8050 \\"
    CMD+="\n    -p 2222:22 \\"
    CMD+="\n    -p 11434:11434 \\"
    
    # Agregar GPU si está disponible
    if [[ "$GPU_SUPPORT" == "true" ]]; then
        CMD+="\n    --gpus all \\"
    fi
    
    # Variables de entorno
    CMD+="\n    -e MODEL_NAME=codellama:7b \\"
    CMD+="\n    -e OLLAMA_HOST=0.0.0.0 \\"
    CMD+="\n    -e OLLAMA_BASE_URL=http://0.0.0.0:11434 \\"
    
    # Volúmenes con nombres consistentes
    CMD+="\n    -v agente-ollama-models:/root/.ollama \\"
    CMD+="\n    -v agente-knowledge:/app/knowledge_base \\"
    CMD+="\n    -v agente-logs:/app/logs \\"
    CMD+="\n    -v agente-r-libs:/app/R_libs \\"
    CMD+="\n    -v agente-node-modules:/app/node_modules \\"
    CMD+="\n    agente-optimizacion:latest"
    
    echo -e "$CMD"
    
    echo ""
    echo "Acceso a servicios:"
    echo "  - Web UI: http://localhost:8050"
    echo "  - SSH: ssh -p 2222 root@localhost (contraseña: opti2025)"
    echo "  - Ollama API: http://localhost:11434"
    echo ""
    echo "Características incluidas:"
    echo "  - Python 3.12 con librerías de ML/AI"
    echo "  - Node.js 20.x con ESLint, Prettier, TypeScript"
    echo "  - R 4.x con tidyverse y herramientas de análisis"
    echo "  - Ollama con modelo codellama:7b"
    
    if [[ "$GPU_SUPPORT" == "true" ]]; then
        echo "  - CUDA toolkit para soporte GPU"
        echo ""
        echo -e "${GREEN}✓ Soporte GPU habilitado${NC}"
    else
        echo ""
        echo -e "${YELLOW}⚠ Ejecutando sin GPU (solo CPU)${NC}"
    fi
    
    echo ""
    echo "Comandos útiles:"
    echo "  - Ver logs: docker logs -f agente-optimizacion"
    echo "  - Acceder al contenedor: docker exec -it agente-optimizacion bash"
    echo "  - Verificar GPU dentro del contenedor: docker exec agente-optimizacion /app/check_gpu.sh"
    echo "  - Ver modelos Ollama: docker exec agente-optimizacion ollama list"
    echo "  - Detener contenedor: docker stop agente-optimizacion"
    echo "  - Iniciar contenedor: docker start agente-optimizacion"
    echo ""
    echo "Para desarrollo:"
    echo "  - Montar código local: -v \$(pwd)/source:/app/source"
    echo "  - Modo debug: -e DEBUG=true"
    echo ""
}

# Función principal
main() {
    clear
    
    # Guardar estado de GPU
    export GPU_SUPPORT="false"
    
    # Ejecutar pasos
    check_requirements
    cleanup_old
    prepare_files
    build_image
    create_volumes
    show_instructions
    
    # Guardar configuración
    echo "GPU_SUPPORT=$GPU_SUPPORT" > .build_config
    echo ""
    echo "Configuración guardada en .build_config"
}

# Verificar si se ejecuta como script principal
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main
fi