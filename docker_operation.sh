#!/bin/bash

# ---------------------------------------------------------------
# 脚本设计文档
#
# 功能概述:
# 本脚本提供了一系列函数，用于检查和管理Docker及Docker Compose服务。
# 包括检测安装状态、加载镜像、管理Docker Compose配置和检查容器运行状态。
#
# 函数列表:
# 1. checkDockerServicesa
# 2. extractDockerImages
# 3. manageDockerCompose
# 4. checkDockerComposeServices
# 5. isContainerRunning
# ---------------------------------------------------------------

# 函数: checkDockerServices
# 功能: 检测Docker和Docker Compose是否安装并运行
# 输入: 无
# 输出: Docker和Docker Compose的安装和运行状态
# 返回值: 如果Docker或Docker Compose未安装或未运行，则返回1
# 示例:
#   checkDockerServices
function checkDockerServices () {
    # 检测 Docker 是否安装
    if command -v docker >/dev/null 2>&1; then
        # 检测 Docker 服务是否运行
        if systemctl is-active --quiet docker; then
            logInfo "Docker 服务正在运行."
        else
            logError "Docker 服务未运行."
            return 1
        fi
    else
        logError "Docker 未安装."
        return 1
    fi

    # 检测 Docker Compose 是否安装
    if command -v docker-compose >/dev/null 2>&1; then
        logInfo "Docker Compose 已安装."
    else
        logError "Docker Compose 未安装."
        return 1
    fi
    return 0
}

# 函数: extractDockerImages
# 功能: 解压指定文件夹内的所有Docker镜像tar包
# 输入: image_dir - 镜像文件所在目录
# 输出: 镜像加载过程的日志信息
# 返回值: 如果目录不存在或任何镜像加载失败，则返回1
# 示例:
#   extractDockerImages "/path/to/image_dir"
function extractDockerImages () {
    if [ "$#" -ne 1 ]; then
        for arg in "$@"; do
            logError "无效的参数：${arg}"
        done
        logError "需要指定镜像文件所在目录"
        return 1
    fi
    local image_dir=$1

    # 确保镜像目录存在
    if [ ! -d "${image_dir}" ]; then
        logError "镜像目录不存在: ${image_dir}"
        return 1
    fi

    # 遍历目录中的所有 tar 包并解压
    for image_tar in "${image_dir}"/*.tar.gz; do
        if [ -f "${image_tar}" ]; then
            if ! docker load -i "${image_tar}"; then
                logError "镜像加载失败: ${image_tar}"
                return 1
            fi
        else
            logError "未找到镜像文件: ${image_tar}"
            return 1
        fi
    done
    return 0
}

# 函数: manageDockerCompose
# 功能: 对指定文件夹中的所有Docker Compose文件执行操作
# 输入: folder_path - 包含Docker Compose文件的目录路径
#      action - 操作类型（up, down, start, stop, restart）
# 输出: Docker Compose操作的日志信息
# 返回值: 如果目录不存在或操作无效，则返回1
# 示例:
#   manageDockerCompose "/path/to/compose_files" "up"
function manageDockerCompose () {
    if [ "$#" -ne 3 ]; then
        for arg in "$@"; do
            logError "无效的参数：${arg}"
        done
        logError "需要指定包含 Docker Compose 文件的目录路径和操作类型"
        return 1
    fi
    local folder_path=$1
    local action=$3
    local file_path=$2
    # 检查文件夹是否存在
    if [ ! -d "${folder_path}" ]; then
        logError "错误：文件夹不存在 ${folder_path}"
        return 1
    fi

    # 遍历文件夹中的所有yml文件
    for compose_file in ${folder_path}/${file_path}.yml; do
        # 检查是否真的是文件
        if [ ! -f "${compose_file}" ]; then
            continue
        fi
        case ${action} in
            up)
                docker-compose -f "${compose_file}" up -d
                ;;
            down)
                docker-compose -f "${compose_file}" down
                ;;
            start)
                docker-compose -f "${compose_file}" start
                ;;
            stop)
                docker-compose -f "${compose_file}" stop
                ;;
            restart)
                docker-compose -f "${compose_file}" restart
                ;;
            *)
                logWarning "无效的操作：${action}"
                return 1
                ;;
        esac
    done
    return 0
}

# checkDockerComposeServices 函数用于检查指定目录下的 Docker Compose 服务是否都处于指定状态。
# 参数：
#   folder_path: 一个包含 Docker Compose 配置文件（.yml 文件）的目录路径。
#   check_status: 期望的 Docker 服务状态，例如 "running"、"restarting" 等。
# 返回值：
#   如果所有服务都处于 check_status 指定的状态，函数将返回 0。
#   如果有任何服务不处于 check_status 指定的状态，函数将返回 1。
function checkDockerComposeServices () {
    if [ "$#" -ne 3 ]; then
        for arg in "$@"; do
            logError "无效的参数：${arg}"
        done
        logError "需要指定包含 Docker Compose 文件的目录路径和期望的 Docker 服务状态"
        return 1
    fi
    local folder_path="$1"  # 要检查的目录路径
    local file_path="$2"
    local check_status="$3"  # 期望的 Docker 服务状态
    local all_running=true  # 一个标志，表示所有服务是否都处于 check_status 指定的状态

    # 遍历目录中的所有 .yml 文件
    for file in "${folder_path}"/${file_path}.yml; do
        pushd "$(dirname "${file}")"  >/dev/null || continue  # 切换到文件所在的目录
        # 使用 docker-compose 和 docker inspect 命令获取服务的状态
        local services_status=$(docker-compose -f "${file}" ps -q | xargs -r docker inspect -f '{{.State.Status}}')

        # 检查服务的状态
        if echo "${services_status}" | grep -qv "${check_status}"; then
            logWarning "由 ${file} 管理的服务存在未处于 ${check_status} 状态的情况。"
            all_running=false  # 如果有服务不处于 check_status 状态，设置 all_running 为 false
        else
            logInfo "${file_path} 服务处于 ${check_status} 状态。"
        fi

        popd  >/dev/null || continue # 返回之前的目录
    done

    # 如果有任何服务不处于 check_status 状态，返回 1
    if [ "${all_running}" = false ]; then
        return 1
    fi
    return 0
}

# 函数: isContainerRunning
# 功能: 检查指定名称的容器是否正在运行
# 输入: container_name - 容器名称
# 输出: 容器的运行状态
# 返回值: 如果容器正在运行，返回0；不存在返回2；其他状态返回1
# 示例:
#   isContainerRunning "your_container_name"
function isContainerRunning () {
    if [ "$#" -ne 1 ]; then
        for arg in "$@"; do
            logError "无效的参数：${arg}"
        done
        logError "需要指定容器名称"
        return 1
    fi
    
    local container_name="$1"

    # 检查容器是否存在
    if ! docker inspect "${container_name}" &>/dev/null; then
        logError "未找到容器 '${container_name}'。"
        return 2
    fi

    # 获取容器的详细状态
    local status=$(docker inspect --format '{{.State.Status}}' "${container_name}")

    if [ "${status}" == "running" ]; then
        logInfo "'${container_name}' 正在运行。"
        return 0
    else
        logError "'${container_name}' 的状态为：${status}。"
        return 1
    fi
}

function pullAndPackImagesFromCompose () {
    if [ "$#" -ne 2 ]; then
        for arg in "$@"; do
            logError "无效的参数：${arg}"
        done
        logError "需要指定包含 Docker Compose 文件的目录路径和目标目录路径"
        return 1
    fi
    local compose_dir="$1"  # 包含能够被docker-compose调用文件存放的文件夹路径
    local target_dir="$2"  # docker镜像压缩包存放路径

    # 确保目标目录存在
    if [ ! -d "${target_dir}" ]; then
        mkdir -p "${target_dir}"
    fi

    # 遍历指定目录下的所有 docker-compose.yaml 文件
    for compose_file in "${compose_dir}"/*.yml; do
        if [ ! -f "${compose_file}" ]; then
            continue
        fi
        # 读取镜像列表并拉取镜像
        local images=$(grep 'image:' "${compose_file}" | awk '{print $2}')
        logInfo "镜像列表:${images[@]}"
        unique_images=($(echo "${images[@]}" | tr ' ' '\n' | sort -u))
        logInfo "去重后镜像列表:${unique_images[@]}"
        # 拉取并打包镜像
        for image in "${unique_images[@]}"; do
            local image_name=$(echo "$image" | cut -d '/' -f 3 | cut -d ':' -f 1)  # 去掉镜像来源服务器、目录和版本
            local image_version=$(echo "$image" | cut -d ':' -f 2)  # 获取镜像版本
            local tar_name="${image_name}_${image_version}.tar.gz"  # 生成tar包名，包含镜像名和版本

            logInfo "拉取并打包镜像：${image} --> ${tar_name}"
            docker pull "${image}"
            if [ $? -ne 0 ]; then
                logError "拉取镜像失败"
                return 1
            fi
            docker save -o "${target_dir}/${tar_name}" "${image}"
            if [ $? -ne 0 ];then
                logError "打包镜像失败"
                return 1
            fi
        done
    done

    logInfo "所有镜像处理完毕。"
    return 0
}

# 函数: stopAndRemoveDockeContainers
# 用途: 停止并删除一系列 Docker 容器
# 参数:
#   $1 - 要停止和删除的 Docker 容器名称数组

function stopAndRemoveDockeContainers () {
    if [ "$#" -eq 1 ] && [ "$1" == "" ]; then
        logError "错误：需要至少一个容器名称"
        return 1
    fi
    local flag=true
    # 遍历所有容器名称
    for container in "$@"; do
        # 检查容器是否存在
        if ! docker inspect "${container}" &>/dev/null; then
            return 0
        fi
        # 停止容器
        docker stop ${container} > /dev/null 2>&1
        if [ $? -ne 0 ]; then
            flag=false
            logInfo "无法停止容器 '${container}'，可能容器不存在或已停止"
        else
            logInfo "容器 '${container}' 已停止"
        fi
        # 删除容器
        docker rm ${container} > /dev/null 2>&1
        if [ $? -ne 0 ]; then
            flag=false
            logInfo "无法删除容器 '${container}'"
        fi
    done
    if [ "${flag}" = false ]; then
        return 1
    fi
    return 0
}

# 函数: removeDockeBridges
# 用途: 停止并删除一系列 Docker 网桥
# 参数:
#   $1 - 要停止和删除的 Docker 网桥名称数组

function removeDockeBridges () {
    if [ "$#" -eq 1 ] && [ "$1" == "" ]; then
        logError "错误：需要至少一个网桥名称"
        return 1
    fi
    local flag=true

    # 遍历所有网桥名称
    for bridge in "$@"; do
        # 删除网桥
        docker network rm ${bridge} > /dev/null 2>&1
        if [ $? -ne 0 ]; then
            flag=false
            logWarning "无法删除网桥 '${bridge}'，可能网桥不存在或已停止"
        else
            logInfo "网桥 '${bridge}' 已停止"
        fi
    done
    if [ "${flag}" = false ]; then
        return 1
    fi
    return 0
}



# 函数: checkAndInstallDockerServices
# 功能: 检测并安装Docker和Docker Compose是否安装并运行
# 输入: 无
# 输出: Docker和Docker Compose的安装和运行状态
# 返回值: 如果Docker或Docker Compose未安装或未运行，则返回1
# 示例:
#   checkAndInstallDockerServices
function checkAndInstallDockerServices () {
    # 检测 Docker 是否安装
    if command -v docker >/dev/null 2>&1; then
        # 检测 Docker 服务是否运行
        if systemctl is-active --quiet docker; then
            docker -v
        else
            service docker start 2>&1
            systemctl enable  docker
            systemctl restart docker.service
            docker -v
        fi
    else
        if [[ -d ${DOCKER_FILE_INSTALL_DIR} ]]; then
            cp ${DOCKER_FILE_INSTALL_DIR}/_docker/* /usr/bin/
            cp ${DOCKER_FILE_INSTALL_DIR}/_service/docker.service /etc/systemd/system/
            chmod +x /usr/bin/docker*   /usr/bin/containerd*   /usr/bin/ctr   /usr/bin/runc
            chmod 754 /etc/systemd/system/docker.service
            service docker start 2>&1
        else
            curl -fsSL https://get.docker.com -o get-docker.sh 2>&1
            sudo sh get-docker.sh --mirror Aliyun 2>&1
            service docker start 2>&1
        fi
        systemctl enable  docker
        systemctl restart docker.service
        docker -v
    fi
    # 检测 Docker Compose 是否安装
    if command -v docker-compose >/dev/null 2>&1; then
        docker-compose -v
    else
        if [[ -d ${DOCKER_FILE_INSTALL_DIR}_compose ]]; then
           cp -f ${DOCKER_FILE_INSTALL_DIR}_compose/docker-compose-`uname -m` /usr/bin/docker-compose
        else
           curl -L https://get.daocloud.io/docker/compose/releases/download/v2.11.1/docker-compose-`uname -s`-`uname -m` -o /usr/local/bin/docker-compose 2>&1
        fi
        chmod +x /usr/bin/docker-compose
        ln -sf  /usr/bin/docker-compose    /usr/local/bin/docker-compose
        docker-compose -v
    fi
    docker-compose version 1>/dev/null 2>/dev/null
    if [ $? != 0 ];then
        logError "docker-compose 未正常安装，请先安装 docker-compose 后再次执行本脚本"
        exit
    fi
    return 0
}


# ---------------------------------------------------------------
# 以下部分为函数调用示例（根据实际需要取消注释并使用）
# ---------------------------------------------------------------

# checkDockerServices
# extractDockerImages "/path/to/image_dir"
# manageDockerCompose "/path/to/compose_files" "xxxx" "up"
# checkDockerComposeServices "/path/to/folder"
# isContainerRunning "your_container_name"
