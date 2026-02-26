# Day0 — 环境准备与常见坑（Ubuntu 22.04 + ROS2 Humble）

> 目标：让你在“干净机器/新同学电脑”上也能最小化踩坑地复现本项目。  
> 原则：先跑通 ROS2 基础，再跑本仓库脚本；遇到问题优先用“验证命令”定位。
> 已有ROS2 Humble环境请直接跳到第二步


---
## 0) ROS2 Humble 官方安装步骤

> 官方参考（建议收藏）：  
> - https://docs.ros.org/en/humble/Installation/Ubuntu-Install-Debs.html  
> - https://docs.ros.org/en/humble/Installation.html

### 0.1 确认系统版本（必须是 22.04）

```bash
. /etc/os-release && echo "$NAME $VERSION"
```
### 0.2 设置 UTF-8 locale

```bash
locale  # 看看是否 UTF-8
sudo apt update && sudo apt install -y locales
sudo locale-gen en_US en_US.UTF-8
sudo update-locale LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8
export LANG=en_US.UTF-8
locale  # 再验证一次
```
### 0.3 启用 Ubuntu Universe 源（ROS2 依赖会用到）

```bash
sudo apt install -y software-properties-common
sudo add-apt-repository universe
```
### 0.4 配置 ROS2 apt 源（官方推荐：ros2-apt-source）

```bash
sudo apt update && sudo apt install -y curl

export ROS_APT_SOURCE_VERSION=$(
  curl -s https://api.github.com/repos/ros-infrastructure/ros-apt-source/releases/latest |
  grep -F "tag_name" | awk -F\\" '{print $4}'
)

curl -L -o /tmp/ros2-apt-source.deb \
  "https://github.com/ros-infrastructure/ros-apt-source/releases/download/${ROS_APT_SOURCE_VERSION}/ros2-apt-source_${ROS_APT_SOURCE_VERSION}.$(. /etc/os-release && echo ${UBUNTU_CODENAME:-${VERSION_CODENAME}})_all.deb"

sudo dpkg -i /tmp/ros2-apt-source.deb
```
### 0.5 安装 ROS2 Humble

```bash
sudo apt update
sudo apt upgrade -y

# 推荐：桌面版（含 RViz / demos / tutorials）
sudo apt install -y ros-humble-desktop

# （可选）更精简：只装基础
# sudo apt install -y ros-humble-ros-base
```

### 0.6 环境生效（每次开新终端都要 source）
```bash
source /opt/ros/humble/setup.bash
# 可选：写进 bashrc（新手更省事）
# echo "source /opt/ros/humble/setup.bash" >> ~/.bashrc
# source ~/.bashrc
```

---

## 1) 最低要求（你需要具备什么）
- Ubuntu 22.04
- ROS2 Humble（推荐 desktop 发行版）
- Python3（系统自带即可）
- colcon（用于构建 ROS2 workspace）
- C++ 编译工具链（build-essential）

---

## 2) 一次性安装（最常见组合）
> 说明：以下命令是“通用 ROS2/colcon 工程”常见依赖清单；不同机器可能略有差异。

```bash
sudo apt update
sudo apt install -y \
  build-essential cmake git \
  python3-pip python3-venv \
  python3-colcon-common-extensions \
  python3-rosdep python3-vcstool \
  python3-argcomplete
```
### rosdep 初始化（只需一次）

```bash
sudo rosdep init || true
rosdep update
```

## 3) 每次开新终端都要做的事（最容易忘）
### 3.1 Source ROS2 环境

```bash
source /opt/ros/humble/setup.bash
```
### 3.2（可选）Source 你的 workspace
> 当你在仓库根目录构建过后：

```bash
source install/setup.bash
```
## 4) 快速验证（确认“不是环境问题”）
> 在任意终端： 

```bash
printenv ROS_DISTRO
ros2 --help | head
```
> 在仓库根目录（构建后）：

```bash
ros2 pkg list | head
```
## 5) 构建建议（避免常见 colcon 坑）
### 5.1 推荐构建方式

```bash
colcon build --symlink-install --merge-install
```
### 5.2 如果你改了依赖/接口，建议先清理再构建

```bash
rm -rf build install log
colcon build --symlink-install --merge-install
```

## 6) day0的验收命令
```bash
bash -lc 'set -euo pipefail; cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"; set +u; source /opt/ros/humble/setup.bash; set -u; command -v ros2 >/dev/null || { echo DAY0_FAIL:ros2; exit 1; }; [ "${ROS_DISTRO:-}" = humble ] || { echo DAY0_FAIL:distro=${ROS_DISTRO:-empty}; exit 1; }; [ -x tools/env_check.sh ] || { echo DAY0_FAIL:env_check_missing; exit 1; }; [ -f install/setup.bash ] || { echo DAY0_FAIL:not_built; exit 1; }; OUT="$(./tools/env_check.sh 2>&1 || true)"; echo "$OUT" | grep -q "command NOT found\|install/setup.bash not found" && { echo DAY0_FAIL:env_check; exit 1; }; echo DAY0_PASS'
```
> 看到DAY0_PASS 就表示 Day0 通过

## 7) 你遇到问题时，建议你回传的 3 条输出（最省沟通成本）

```bash
pwd
printenv ROS_DISTRO
git status -sb
```
## 8) 常见坑与最小定位方法（按出现频率排序）
### 坑 1：ros2 命令找不到 / 包找不到
现象：ros2: command not found 或 ros2 pkg list 没你的包
原因：没 source /opt/ros/humble/setup.bash 或没 source install/setup.bash
最小修复：按第 3 节重新 source

### 坑 2：消息收不到 / topic 明明在但 echo 没数据
现象：ros2 topic list 有话题，但 ros2 topic echo 没输出
原因：QoS 不匹配、DDS/Domain 不一致
最小定位：
```bash
ros2 topic info -v /YOUR_TOPIC
printenv ROS_DOMAIN_ID
```
### 坑 3：colcon 报 install layout（merged vs non-merged）冲突
现象：提示 install 目录 layout 不一致
原因：之前构建方式不同（是否 merge-install）
最小修复：
```bash
rm -rf build install log
colcon build --symlink-install --merge-install
```
### 坑 4：路径硬编码导致“只在作者机器能跑”
现象：脚本里出现 /root/...，换路径就崩
原则：脚本应基于“脚本所在目录”自动定位仓库根
最小验证：在非仓库目录执行脚本，看是否仍能找到正确路径
### 坑 5：bag 录制/回放版本差异
现象：.db3 放进 repo 体积膨胀或回放失败
原则：bag 属于“运行产物”，应默认 gitignore；只保留生成脚本与少量示例产物（<=10MB）