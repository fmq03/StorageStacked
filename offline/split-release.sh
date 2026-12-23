#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
bundle=${STORAGE_BUNDLE:-zhongxing-storagestacked-offline-20261223}
[[ $bundle =~ ^zhongxing-storagestacked-offline-[0-9]{8}(-[A-Za-z0-9._-]+)?$ ]] || { echo '交付目录名称无效。' >&2; exit 2; }
source_dir=${STORAGE_EXPORT_DIR:-$here/dist/$bundle}
[[ ${source_dir##*/} == "$bundle" ]] || { echo '导出目录名称必须与 STORAGE_BUNDLE 一致。' >&2; exit 2; }
part_bytes=${STORAGE_PART_BYTES:-100000000}
[[ $part_bytes =~ ^[1-9][0-9]{0,8}$ && $part_bytes -le 100000000 ]] || {
    echo 'STORAGE_PART_BYTES 必须为 1 至 100000000 之间的整数。' >&2; exit 2;
}
label=${part_bytes}B
if ((part_bytes % 1000000 == 0)); then label=$((part_bytes/1000000))MB; fi
destination=${STORAGE_SPLIT_DIR:-$here/dist/$bundle-$label}
[[ -f $source_dir/DELIVERY.json && -f $source_dir/zhongxing-storagestacked-offline.tar.gz ]] || {
    echo '请先完成新镜像的导出与验收。' >&2; exit 1;
}
[[ ! -e $destination ]] || { echo "分块目录已存在：$destination" >&2; exit 1; }
python3 - "$source_dir" "$bundle" "$part_bytes" <<'PY'
import json,sys
from pathlib import Path
root = Path(sys.argv[1])
def read(name):
    return json.loads((root/name).read_text())
versions = read('SOURCE_VERSIONS.json')
delivery = read('DELIVERY.json')
assert delivery['image'] == sys.argv[2].replace('zhongxing-storagestacked-', 'zhongxing-storagestacked:', 1)
for report in (delivery, read('ACCEPTANCE.json'), read('VALIDATION.json')):
    assert report['passed'] is True and report['source_versions'] == versions
expected = {item['name']:item['bytes'] for item in delivery['files']}
actual = {p.name:p.stat().st_size for p in root.iterdir() if p.name != 'DELIVERY.json'}
assert expected == actual, '交付目录与验收清单不符'
if sum(actual.values()) > int(sys.argv[3])*989:
    raise SystemExit('分块过小，附件数量将超过上传上限。')
PY
mkdir -p -- "$destination"
# Keep the immutable image first so a draft can receive its completed parts
# while acceptance reports are still being generated.
archive_name=zhongxing-storagestacked-offline.tar.gz
members=("$bundle/$archive_name")
for file in "$source_dir"/*; do
    [[ -f $file ]] || { echo "交付目录含非文件项：$file" >&2; exit 1; }
    [[ ${file##*/} == "$archive_name" ]] || members+=("$bundle/${file##*/}")
done
tar -C "$(dirname -- "$source_dir")" -cf - "${members[@]}" | split -b "$part_bytes" -d -a 4 - "$destination/$bundle.tar.part-"
cp "$here/extract-release.sh" "$destination/extract.sh"
cp "$here/download-release.sh" "$destination/download.sh"
for name in run.sh docker-compat-entrypoint.py run-seccomp-check.sh; do
    cp -- "$here/$name" "$destination/$name"
done
cp -- "$here/../doc/离线交付/DOCKER_COMPATIBILITY.md" "$destination/DOCKER_COMPATIBILITY.md"
python3 - "$source_dir" "$destination" "$bundle" "$part_bytes" <<'PY'
import json,sys
from pathlib import Path
source,destination=map(Path,sys.argv[1:3]);bundle=sys.argv[3]
parts=sorted(destination.glob(bundle+'.tar.part-*'))
part_bytes=int(sys.argv[4])
assert 1<=len(parts)<=989 and all(p.stat().st_size==part_bytes for p in parts[:-1])
assert 0<parts[-1].stat().st_size<=part_bytes
(destination/'PARTS.tsv').write_text(''.join(f'{p.name}\t{p.stat().st_size}\n' for p in parts))
files=[{'name':p.name,'bytes':p.stat().st_size} for p in sorted(source.iterdir()) if p.is_file()]
delivery=json.loads((source/'DELIVERY.json').read_text())
image_bytes=delivery['image_bytes']
archive_bytes=(source/'zhongxing-storagestacked-offline.tar.gz').stat().st_size
metadata={'format':'ordered split tar','part_bytes':part_bytes,'parts':len(parts),
          'total_bytes':sum(p.stat().st_size for p in parts),'delivery_directory':bundle,
          'source_versions':json.loads((source/'SOURCE_VERSIONS.json').read_text()),
          'image':delivery['image'],
          'files':files,'validation':'filenames, sizes, actual extraction and Docker import'}
(destination/'PACKAGE.json').write_text(json.dumps(metadata,ensure_ascii=False,indent=2)+'\n')
(destination/'README.md').write_text(f'''# 三项目离线 Docker 分块包

本包包含三个项目的 Linux amd64 离线 Docker 镜像、运行入口、源码、工具链、模型与验收记录。CoralNPU 支持三组 TCM 容量预设，可关闭 L0 或选择 1、2、4、8 KiB，并分别设置 ITCM 和 DTCM 读取延迟。Vortex 的 TinyLLM 根据配置容量和模型维度确定工作组线程与 warp 使用量。

推荐克隆发布仓库后执行 `bash download.sh`，自动下载分块并解包：

```bash
git clone --branch codex/project-update-20261223 https://github.com/fmq03/StorageStacked.git
cd StorageStacked
bash download.sh
bash run.sh check
bash run.sh
```

下载默认使用单连接，支持续传，已完成且大小符合清单的分块会跳过。每 5 秒显示分块字节数和百分比；连续 60 秒低于 1 字节/秒或单次请求超过 900 秒会重试，每个文件最多尝试 6 次。按 Ctrl+C 可停止下载并保留续传文件。

下载全部 `{bundle}.tar.part-*`、`PARTS.tsv`、`extract.sh`，以及 `run.sh`、`docker-compat-entrypoint.py`、`run-seccomp-check.sh`、`DOCKER_COMPATIBILITY.md` 四个启动补丁文件，放在同一个目录，然后执行：

```bash
bash extract.sh
cd {bundle}
bash run.sh
```

可以用 `bash extract.sh /目标路径` 指定解压位置。已有交付目录不会被覆盖。脚本需要 Linux 上的 Bash、tar 和常用命令，不需要 Python。

共 {len(parts)} 块，每块上限 {part_bytes:,} 字节，最后一块 {parts[-1].stat().st_size:,} 字节。脚本核对文件名和大小，按清单顺序合并并解包，直接恢复完整交付目录，不额外保存合并后的大 tar 文件。镜像在交付目录中保持 gzip 压缩，首次运行 `bash run.sh check` 自动导入并检查工具，随后执行 `bash run.sh` 断网运行五项验收。

分块共 {metadata["total_bytes"]:,} 字节，镜像归档 {archive_bytes:,} 字节，Docker 镜像 {image_bytes:,} 字节；导入时还需要展开临时空间，默认验收会生成数 GiB 结果。下载目录、结果目录和 Docker 数据目录如果在同一块磁盘，建议至少预留 150 GB 可用空间；如果在不同磁盘，需要分别检查各自剩余空间。首次导入和默认验收可能耗时数十分钟。`PACKAGE.json` 记录源码版本与文件大小；解包后的 `VALIDATION.json` 和 `ACCEPTANCE.json` 是本次制作方的实际验收摘要。

分块是一个外层 tar 的连续片段，不能逐块单独解压。Docker 镜像已压缩，外层不重复压缩。
''')
print(f'分块完成：{destination}，{len(parts)} 块，总计 {metadata["total_bytes"]} 字节。')
PY
