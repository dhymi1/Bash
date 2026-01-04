#!/usr/bin/env bash
# =============================================================================
# FORÇA_TOTAL_SSD.sh - Limpeza EXTREMA de SSD (SATA/NVMe) - Use com MUITO cuidado!
# =============================================================================
# 2025/2026 - Versão agressiva para casos difíceis
#
# NÃO execute sem entender exatamente o que está fazendo!
# Recomendado rodar de um Live USB (Ubuntu/Mint/etc)
# =============================================================================

set -euo pipefail

echo -e "\n\033[1;31m==================================================="
echo "       LIMPEZA EXTREMA DE SSD - ÚLTIMA CHANCE       "
echo "===================================================\033[0m\n"

# -----------------------------------------------------------------------------
# 1. VERIFICAÇÕES INICIAIS
# -----------------------------------------------------------------------------

if [[ $EUID -ne 0 ]]; then
    echo "Erro: Este script precisa ser executado como root (sudo)."
    exit 1
fi

# Pacotes necessários
command -v nvme >/dev/null 2>&1 || { echo "Instalando nvme-cli..."; apt update -qq && apt install -y nvme-cli; }
command -v wipefs >/dev/null 2>&1 || apt install -y util-linux
command -v parted >/dev/null 2>&1 || apt install -y parted

echo -e "\nDiscos detectados no momento:\n"
lsblk -o NAME,SIZE,TYPE,MODEL,SERIAL | grep -v '^loop'

echo -e "\nNVMe detectados:\n"
nvme list 2>/dev/null || echo "(nenhum nvme encontrado ou pacote não instalado)"

# -----------------------------------------------------------------------------
# 2. ESCOLHA DO DISCO (MUITA ATENÇÃO AQUI!)
# -----------------------------------------------------------------------------

read -r -p "Digite o dispositivo que deseja APAGAR (exemplo: /dev/nvme0  ou  /dev/sda): " DISCO

if [[ ! $DISCO =~ ^/dev/(sd|nvme|vd)[a-z0-9]+ ]]; then
    echo "Nome de dispositivo inválido! Abortando..."
    exit 1
fi

# Proteção extra contra /dev/sda em máquinas comuns
if [[ $DISCO == "/dev/sda" ]]; then
    echo -e "\033[1;33mAtenção! /dev/sda normalmente é o disco principal do sistema!\033[0m"
    read -r -p "Tem CERTEZA que quer continuar? Digite 'SIM-DO-CONTRA' para prosseguir: " CONFIRMA
    [[ $CONFIRMA != "SIM-DO-CONTRA" ]] && { echo "Operação cancelada."; exit 1; }
fi

echo -e "\n\033[1;31mVOCÊ VAI APAGAR TUDO EM: $DISCO\033[0m"
echo "Última chance de desistir!!"
read -r -p "Digite 'APAGAR_AGORA' para continuar: " ULTIMA_CONFIRMA

if [[ $ULTIMA_CONFIRMA != "APAGAR_AGORA" ]]; then
    echo "Operação cancelada."
    exit 0
fi

# -----------------------------------------------------------------------------
# 3. LIMPEZA EXTREMA - ORDEM DO MAIS EFETIVO AO MAIS BRUTAL
# -----------------------------------------------------------------------------

echo -e "\n→ Desmontando tudo que estiver montado em $DISCO..."
umount ${DISCO}* 2>/dev/null || true
umount /mnt/* 2>/dev/null || true

echo -e "\n→ Removendo todas assinaturas de filesystem (wipefs -a)..."
wipefs --all --force "$DISCO"

# -----------------------------------------------------------------------------
# NVMe tem prioridade - tenta métodos nativos mais eficientes e seguros
# -----------------------------------------------------------------------------
if [[ $DISCO =~ ^/dev/nvme ]]; then
    echo -e "\n→ DISCO NVMe detectado! Tentando métodos nativos..."

    # Tenta sanitize (mais completo - NVMe 1.3+) - Block Erase
    echo "Tentando nvme sanitize Block Erase (-a 2)..."
    nvme sanitize "$DISCO" -a 2 --no-secure || echo "Sanitize Block Erase não suportado ou falhou"

    # Tenta sanitize Crypto Erase (muito rápido se o disco suportar)
    echo "Tentando nvme sanitize Crypto Erase (-a 4)..."
    nvme sanitize "$DISCO" -a 4 || echo "Crypto Erase não suportado"

    # Último recurso NVMe: format com User Data Erase (quase sempre funciona)
    echo "Tentando nvme format com User Data Erase (-s 1)..."
    nvme format "$DISCO" -s 1 || {
        echo "Tentando Crypto Erase via format (-s 2)..."
        nvme format "$DISCO" -s 2 || echo "Format NVMe também falhou"
    }
fi

# -----------------------------------------------------------------------------
# SATA SSDs ou fallback para todos os casos
# -----------------------------------------------------------------------------

echo -e "\n→ Zerando cabeçalho + tabela de partição (4MiB)..."
dd if=/dev/zero of="$DISCO" bs=1M count=4 status=progress conv=fsync

echo -e "\n→ Criando nova tabela GPT limpa..."
parted -s "$DISCO" mklabel gpt

# -----------------------------------------------------------------------------
# Medidas brutas finais (só se necessário - desgasta mais o SSD)
# -----------------------------------------------------------------------------
echo -e "\n→ TRIM completo no disco inteiro (blkdiscard)..."
blkdiscard -v -f "$DISCO" 2>/dev/null || echo "blkdiscard não suportado neste dispositivo"

echo -e "\n→ Finalizando limpeza agressiva..."
sync
sleep 2
partprobe "$DISCO" 2>/dev/null || true

echo -e "\n\033[1;32m==================================================="
echo "          Processo finalizado!"
echo "  Verifique com:   lsblk -f   e   nvme list"
echo "===================================================\033[0m\n"

echo "Se ainda tiver problemas, o SSD pode estar com firmware com defeito"
echo "ou com bloqueio físico (alguns modelos empresariais/SED)."
