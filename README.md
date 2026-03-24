# tars_json_codegen

一个 Dart 命令行工具：从 Tars IDL（`.tars`）生成带 `json_serializable` 兼容注解的 Dart Model。

## 特性

- 扫描目录下的 `.tars` 文件，提取 `struct` / `enum` 并生成同名 `.dart` 文件
- 解析 `#include` / `include`（相对路径），自动递归生成依赖的 `.tars`
- 生成 `@JsonSerializable(explicitToJson: true)`、`part '*.g.dart'`、`@JsonValue`（enum）和必要的 `@JsonKey(defaultValue/name)`
- 默认会把“类型名”加上 module 前缀（例如 `company::Company` → `CompanyCompany`），避免跨文件同名冲突并兼容 json_serializable 的代码生成（可用 `--no-module-prefix` 关闭）

## 使用

### 全局安装（推荐）

在本工具目录执行：

```bash
dart pub global activate --source path .
```

确保你的 `PATH` 包含 `PUB_CACHE\\bin`（例如 `F:\\.pub\\Cache\\bin` 或 `C:\\Users\\<you>\\AppData\\Local\\Pub\\Cache\\bin`）。

之后在任意 Flutter/Dart 项目目录下都可以直接运行：

```bash
tars_json_codegen ^
  -i F:\repo\docs\disp-doc\6-tars\T1 ^
  -r F:\repo\docs\disp-doc\6-tars\T1 ^
  -o F:\repo\flutter\t1-client\monitor_desktop\packages\tdms_web\lib\src\tars_json ^
  -I F:\repo\docs\disp-doc\6-tars\T1
```

### 直接运行（不安装）

先在本工具目录安装依赖：

```bash
cd tools/tars_json_codegen
dart pub get
```

生成（推荐把 `-r/--root` 指到你的 tars 根目录，这样输出目录结构与 tars 一致）：

```bash
dart run bin/tars_json_codegen.dart ^
  -i F:\repo\docs\disp-doc\6-tars\T1 ^
  -r F:\repo\docs\disp-doc\6-tars\T1 ^
  -o F:\repo\flutter\t1-client\monitor_desktop\packages\tdms_web\lib\src\tars_json ^
  -I F:\repo\docs\disp-doc\6-tars\T1
```

如果入口是单个文件：

```bash
dart run bin/tars_json_codegen.dart ^
  -i F:\repo\docs\disp-doc\6-tars\T1\basic_data\company.tars ^
  -r F:\repo\docs\disp-doc\6-tars\T1 ^
  -o F:\repo\flutter\t1-client\monitor_desktop\packages\tdms_web\lib\src\tars_json
```

生成完成后，在“使用这些 Model 的 Dart/Flutter 包”里运行 build_runner：

```bash
dart run build_runner build --delete-conflicting-outputs
```
