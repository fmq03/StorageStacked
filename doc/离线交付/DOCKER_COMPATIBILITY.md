# Docker 编译兼容说明

## 阶段二启动方式

请使用 [offline-20261223](https://github.com/fmq03/StorageStacked/releases/tag/offline-20261223) 配套的 `run.sh` 和 `docker-compat-entrypoint.py`。按[源码分支的离线使用说明](https://github.com/fmq03/StorageStacked/blob/codex/project-update-20261223/doc/离线交付/README.md)下载后，仓库根目录和解包目录均可启动。

```bash
docker version
bash run.sh check
bash run.sh vortex smoke
```

先看 `docker version` 的服务端版本。工具检查成功后，等待 SMOKE 编译、仿真和校验三步结束。检查本次 `results/<运行编号>/summary.json` 中的 `passed` 是否为 `true`，再核实回读值为 `42`。

## 编译阶段的已知问题

有些旧版 Docker 环境会在创建编译进程时出现以下错误。

```text
clang++: fatal error: unable to execute command: posix_spawn failed: Operation not permitted
```

早期排查发现，旧版默认策略对 `clone3` 返回 `EPERM` 时，镜像内的 glibc 无法回退到 `clone`。默认启动脚本保留 Docker 的 seccomp 策略，在容器中追加过滤器，使 `clone3` 返回 `ENOSYS`。兼容入口来自只读挂载，使用容器内的 Python。安装过滤器失败时进程报错退出。容器内的交互式 `shell` 也继承该过滤器和 `no_new_privs`。

若出现上述错误，请先确认启动脚本和镜像属于同一版本，并检查 `results/<运行编号>/vortex/smoke/build.log`。使用仓库入口时，脚本位于 `offline/`。使用离线包时，确保 `run.sh` 和 `docker-compat-entrypoint.py` 在同一目录。`run-seccomp-check.sh` 会关闭该次容器的 seccomp，仅供显式诊断，正常运行使用 `run.sh`。

## 历史验证范围

2026 年 10 月曾在 Docker 29.1.3 上模拟旧版拒绝行为，检查兼容入口和其他被拒绝的系统调用。该记录没有覆盖真实 Docker 20.10.0 服务端。历史测试不能代替当前镜像和本机环境的运行结果。
