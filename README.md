# tars_json_codegen

一个 Dart 命令行工具：从 Tars IDL（`.tars`）生成带 `json_serializable` 兼容注解的 Dart Model。

## 特性

- 扫描目录下的 `.tars` 文件，提取 `struct` / `enum` 并生成同名 `.dart` 文件
- 解析 `#include` / `include`（相对路径），自动递归生成依赖的 `.tars`
- 生成 `@JsonSerializable(explicitToJson: true)`、`part '*.g.dart'`、`@JsonValue`（enum）和必要的 `@JsonKey(defaultValue/name)`
- 默认会把“类型名”加上 module 前缀（例如 `company::Company` → `CompanyCompany`），避免跨文件同名冲突并兼容 json_serializable 的代码生成（可用 `--no-module-prefix` 关闭）
- 默认会把输出文件放到以 module 命名的子目录下（可用 `--no-module-subdir` 关闭）

## 使用

### 全局安装

将工具安装到全局环境中：

```bash
dart pub global activate --source path .
```

*注：确保你的系统 `PATH` 包含 `PUB_CACHE/bin`（如 `C:\Users\<user>\AppData\Local\Pub\Cache\bin` 或 `~/.pub-cache/bin`），以便在任意目录执行 `tars_json_codegen`。*

### 运行命令

全局激活后，可以在任何 Flutter/Dart 项目中直接调用：

```bash
tars_json_codegen -i <tars_dir_or_file> -o <output_dart_dir> [-r <root_dir>] [-I <include_dir>]
```

**示例（基于目录）：**
推荐把 `-r/--root` 指到你的 tars 根目录，这样输出目录结构与 tars 一致：

```bash
tars_json_codegen ^
  -i ./path/to/tars/dir ^
  -r ./path/to/tars/dir ^
  -o ./lib/src/tars_json ^
  -I ./path/to/tars/dir
```

**示例（单个文件）：**
```bash
tars_json_codegen ^
  -i ./path/to/tars/dir/company.tars ^
  -r ./path/to/tars/dir ^
  -o ./lib/src/tars_json
```

### 生成序列化代码

生成完成后，在“使用这些 Model 的 Dart/Flutter 包”里运行 build_runner：

```bash
dart run build_runner build --delete-conflicting-outputs
```
