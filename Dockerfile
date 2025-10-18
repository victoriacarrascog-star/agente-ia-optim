FROM python:3.11-slim-bookworm


# (… lo que tengas antes: apt-get, WORKDIR /app, COPY requirements.txt, RUN pip install, COPY app/ …

# Variables de entorno
ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    APP_BASE_PATH=/app/base \
    APP_SOURCE_PATH=/app/source \
    APP_KNOWLEDGE_BASE_PATH=/app/knowledge_base \
    APP_LOGS_PATH=/app/logs \
    OLLAMA_BASE_URL=http://0.0.0.0:11434 \
    MODEL_NAME=codellama:7b \
    OLLAMA_HOST=0.0.0.0 \
    NODE_VERSION=20.x \
    NVIDIA_VISIBLE_DEVICES=all \
    NVIDIA_DRIVER_CAPABILITIES=compute,utility

# Instalar dependencias del sistema y repositorios
# Instalar herramientas de sistema y librerías necesarias
# Instalar herramientas de sistema y librerías necesarias (compatible con Debian trixie)
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    curl wget gnupg lsb-release ca-certificates openssh-server \
    vim nano git build-essential gcc g++ make cmake pkg-config \
    procps net-tools lsof htop pciutils \
    libcurl4-openssl-dev libssl-dev libxml2-dev libfontconfig1-dev \
    libharfbuzz-dev libfribidi-dev libfreetype6-dev libpng-dev libtiff-dev libjpeg-dev \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/*


# Instalar CUDA toolkit si está disponible (condicional)
RUN if [ -f /usr/local/cuda/version.txt ]; then \
        echo "CUDA ya instalado"; \
    else \
        apt-get update && \
        apt-get install -y --no-install-recommends \
        nvidia-cuda-toolkit \
        nvidia-cudnn || echo "CUDA toolkit no disponible, continuando sin GPU"; \
    fi && \
    rm -rf /var/lib/apt/lists/*

# Instalar Node.js (v20.x LTS)
RUN curl -fsSL https://deb.nodesource.com/setup_${NODE_VERSION} | bash - \
    && apt-get install -y nodejs \
    && npm install -g npm@latest

# Instalar herramientas de Node.js globalmente
RUN npm install -g \
    eslint@latest \
    prettier@latest \
    eslint-config-airbnb-base@latest \
    eslint-plugin-import@latest \
    eslint-config-prettier@latest \
    eslint-plugin-prettier@latest \
    typescript@latest \
    ts-node@latest \
    nodemon@latest \
    pm2@latest

# Intentar instalar R - No falla si hay errores
RUN echo "=== Instalando R ===" && \
    ( \
        # Intentar con el repositorio oficial de R
        wget -qO- https://cloud.r-project.org/bin/linux/debian/r-project-key.asc | tee /etc/apt/trusted.gpg.d/r-project.asc && \
        DEBIAN_VERSION=$(lsb_release -cs) && \
        echo "deb https://cloud.r-project.org/bin/linux/debian ${DEBIAN_VERSION}-cran40/" | tee /etc/apt/sources.list.d/r-project.list && \
        apt-get update && \
        apt-get install -y r-base r-base-dev \
    ) || ( \
        # Si falla, intentar con los repositorios estándar de Debian
        echo "Instalación desde repositorio R oficial falló, intentando con repositorio estándar de Debian" && \
        rm -f /etc/apt/sources.list.d/r-project.list /etc/apt/trusted.gpg.d/r-project.asc && \
        apt-get update && \
        apt-get install -y r-base r-base-dev \
    ) || ( \
        # Si todo falla, continuar sin R
        echo "ADVERTENCIA: No se pudo instalar R. El contenedor continuará sin soporte para R." \
    ) && \
    rm -rf /var/lib/apt/lists/*

# Instalar paquetes de R solo si R está instalado
RUN if command -v R &> /dev/null; then \
        echo "Instalando paquetes de R..."; \
        R -e "options(repos = c(CRAN = 'https://cloud.r-project.org/')); \
              essentials <- c('jsonlite', 'httr'); \
              install.packages(essentials, dependencies=TRUE); \
              optional <- c('tidyverse', 'devtools', 'roxygen2', 'testthat', 'knitr', \
                           'rmarkdown', 'shiny', 'plumber', 'reticulate', 'ggplot2', \
                           'dplyr', 'readr', 'lintr', 'styler', 'covr', 'pkgdown', \
                           'codetools', 'cyclocomp'); \
              for(pkg in optional) { \
                  tryCatch(install.packages(pkg, dependencies=TRUE), \
                           error=function(e) message(paste('Could not install', pkg))) \
              }"; \
    else \
        echo "R no está instalado, saltando instalación de paquetes de R"; \
    fi

# Instalar Ollama con configuración para escuchar en todas las interfaces
RUN curl -fsSL https://ollama.com/install.sh | sh

# Configurar SSH
RUN mkdir /var/run/sshd \
    && echo 'root:opti2025' | chpasswd \
    && sed -i 's/#PermitRootLogin prohibit-password/PermitRootLogin yes/' /etc/ssh/sshd_config \
    && sed -i 's/#PasswordAuthentication yes/PasswordAuthentication yes/' /etc/ssh/sshd_config

# Crear estructura de directorios
RUN mkdir -p /app/base /app/source /app/knowledge_base/saved_codes /app/logs \
    && mkdir -p /root/.ollama/models \
    && mkdir -p /app/node_modules \
    && mkdir -p /app/R_libs

# Configurar biblioteca de R personalizada
ENV R_LIBS_USER=/app/R_libs

# Instalar librerías Python básicas primero
RUN pip install --no-cache-dir \
    # Dash y componentes
    dash==2.14.1 \
    dash-bootstrap-components==1.5.0 \
    plotly==5.18.0 \
    # Herramientas de análisis
    pylint==3.0.3 \
    black==23.12.1 \
    isort==5.13.2 \
    mypy==1.8.0 \
    flake8==7.0.0 \
    autopep8==2.0.4 \
    # Utilidades
    requests==2.31.0 \
    pandas==2.1.4 \
    numpy==1.26.2 \
    scipy==1.11.4 \
    scikit-learn==1.3.2 \
    # Logging y sistema
    python-dotenv==1.0.0 \
    psutil==5.9.6

# Instalar rpy2 solo si R está disponible
RUN if command -v R &> /dev/null; then \
        pip install --no-cache-dir rpy2==3.5.15; \
    else \
        echo "R no está instalado, saltando instalación de rpy2"; \
    fi

# Instalar PyTorch y TensorFlow - con manejo robusto de errores
RUN echo "=== Instalando PyTorch y TensorFlow ===" && \
    if command -v nvidia-smi &> /dev/null && nvidia-smi &> /dev/null 2>&1; then \
        echo "GPU detectada, instalando versiones con CUDA"; \
        pip install torch==2.1.2+cu118 torchvision==0.16.2+cu118 --index-url https://download.pytorch.org/whl/cu118 || \
        pip install torch torchvision --index-url https://download.pytorch.org/whl/cu118 || \
        echo "Error instalando PyTorch con CUDA, continuando..."; \
        pip install tensorflow==2.15.0 || \
        pip install tensorflow || \
        echo "Error instalando TensorFlow con GPU, continuando..."; \
    else \
        echo "GPU no detectada, instalando versiones CPU"; \
        pip install torch==2.1.2 torchvision==0.16.2 --index-url https://download.pytorch.org/whl/cpu || \
        pip install torch torchvision || \
        echo "Error instalando PyTorch CPU, continuando..."; \
        pip install tensorflow-cpu==2.15.0 || \
        pip install tensorflow-cpu || \
        echo "Error instalando TensorFlow CPU, continuando..."; \
    fi

# Crear archivo de configuración para ESLint
RUN echo '{\n\
  "env": {\n\
    "browser": true,\n\
    "es2021": true,\n\
    "node": true\n\
  },\n\
  "extends": [\n\
    "airbnb-base",\n\
    "prettier"\n\
  ],\n\
  "plugins": ["prettier"],\n\
  "parserOptions": {\n\
    "ecmaVersion": "latest",\n\
    "sourceType": "module"\n\
  },\n\
  "rules": {\n\
    "prettier/prettier": "error"\n\
  }\n\
}' > /app/.eslintrc.json

# Crear archivo de configuración para Prettier
RUN echo '{\n\
  "semi": true,\n\
  "trailingComma": "es5",\n\
  "singleQuote": true,\n\
  "printWidth": 80,\n\
  "tabWidth": 2\n\
}' > /app/.prettierrc.json

# Script para verificar GPU y herramientas instaladas
RUN echo '#!/bin/bash\n\
echo "=== Sistema Operativo ==="\n\
lsb_release -a 2>/dev/null || cat /etc/os-release\n\
echo "\n=== GPU Information ==="\n\
if command -v nvidia-smi &> /dev/null; then\n\
    echo "nvidia-smi is available"\n\
    nvidia-smi 2>/dev/null || echo "nvidia-smi command failed"\n\
else\n\
    echo "nvidia-smi is not available"\n\
    echo "Checking for NVIDIA devices..."\n\
    lspci 2>/dev/null | grep -i nvidia || echo "No NVIDIA devices found"\n\
fi\n\
echo "\n=== CUDA Information ==="\n\
if command -v nvcc &> /dev/null; then\n\
    nvcc --version\n\
else\n\
    echo "CUDA compiler not found"\n\
fi\n\
echo "\n=== Python GPU Libraries ==="\n\
python -c "try:\n    import torch\n    print(f\"PyTorch version: {torch.__version__}\")\n    print(f\"PyTorch CUDA available: {torch.cuda.is_available()}\")\n    print(f\"PyTorch CUDA devices: {torch.cuda.device_count() if torch.cuda.is_available() else 0}\")\nexcept Exception as e:\n    print(f\"PyTorch error: {e}\")" 2>&1\n\
echo ""\n\
python -c "try:\n    import tensorflow as tf\n    print(f\"TensorFlow version: {tf.__version__}\")\n    print(f\"TensorFlow GPUs: {len(tf.config.list_physical_devices(\\"GPU\\"))}\")\nexcept Exception as e:\n    print(f\"TensorFlow error: {e}\")" 2>&1\n\
echo "\n=== R Information ==="\n\
if command -v R &> /dev/null; then\n\
    R --version | head -1\n\
else\n\
    echo "R is not installed"\n\
fi\n\
' > /app/check_gpu.sh && chmod +x /app/check_gpu.sh

# Copiar archivos de la aplicación con nombres correctos
# Copiar archivos de la aplicación con rutas correctas
WORKDIR /app

# Archivos base
COPY app/base/web-interface-dash.py /app/base/
COPY app/base/agent-ollama.py /app/base/

# Archivos source
COPY app/source/source-python-ollama.py /app/source/
COPY app/source/source-javascript-ollama.py /app/source/
COPY app/source/source-r-ollama.py /app/source/




# Exponer puertos
EXPOSE 22 8050 11434

# Volúmenes para persistencia con nombres consistentes
VOLUME ["/root/.ollama", "/app/knowledge_base", "/app/logs", "/app/R_libs", "/app/node_modules"]

# Healthcheck
HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 \
  CMD curl -f http://localhost:8050/ || exit 1

COPY setup.sh /app/setup.sh
RUN sed -i 's/\r$//' /app/setup.sh && chmod +x /app/setup.sh

# Ejecuta setup (si existe) y luego arranca la app de Dash
CMD ["sh","-c","[ -x /app/setup.sh ] && sh /app/setup.sh || true; exec python3 /app/base/web-interface-dash.py"]




