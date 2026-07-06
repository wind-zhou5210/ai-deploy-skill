# Kubernetes 部署策略

> Kubernetes 集群部署策略。生成 K8s Deployment + Service 资源清单，通过 kubectl apply 部署应用，适用于已有 K8s 集群的用户。

---

## 适用场景

- 用户已有 Kubernetes 集群
- 需要容器编排能力（自动扩缩容、滚动更新、自愈）
- 需要更高的可用性和弹性
- 团队已有 K8s 运维经验

## 配置方式

在 `~/.publish/config.json` 中设置：

```json
{
  "deploy_strategy": "kubernetes",
  "k8s": {
    "kubeconfig_path": "~/.kube/config",
    "namespace": "publish",
    "ingress_host": "apps.example.com",
    "image_registry": "registry.example.com"
  }
}
```

| 配置字段 | 必填 | 说明 |
|---------|------|------|
| `k8s.kubeconfig_path` | 是 | kubeconfig 文件路径 |
| `k8s.namespace` | 否 | 部署命名空间（默认 `publish`） |
| `k8s.ingress_host` | 是 | Ingress 主机名 |
| `k8s.image_registry` | 否 | 私有镜像仓库地址 |

## 前置条件

| 组件 | 用途 | 要求 |
|------|------|------|
| Kubernetes 集群 | 运行容器 | 1.20+ |
| kubectl | 命令行工具 | 配置好 kubeconfig |
| 容器镜像仓库 | 存储 Docker 镜像 | 可访问的 registry |
| Ingress Controller | 路由入口 | nginx-ingress 或 traefik |

## 部署流程

```
步骤 1：项目分析（复用核心 analyzers.md）
    ↓
步骤 2：代码修复（复用核心 fixers.md）
    ↓
步骤 3：生成 Dockerfile（复用核心 dockerfiles.md）
    ↓
步骤 4：本地构建并推送镜像
    ├─ docker build -t {registry}/{app_id}:{version} .
    └─ docker push {registry}/{app_id}:{version}
    ↓
步骤 5：生成 K8s 资源清单
    ├─ Deployment（含资源限制、环境变量、健康检查）
    ├─ Service（ClusterIP）
    └─ Ingress（路径路由 /app/{app_id}/）
    ↓
步骤 6：kubectl apply
    └─ kubectl apply -f deploy-{app_id}.yaml
    ↓
步骤 7：等待 Rollout 完成
    └─ kubectl rollout status deployment/{app_id}
    ↓
步骤 8：健康检查
    └─ kubectl get pods + curl Ingress 路径
```

### K8s 资源清单模板

**deploy-{app_id}.yaml：**

```yaml
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {app_id}
  namespace: publish
  labels:
    app: {app_id}
spec:
  replicas: 1
  selector:
    matchLabels:
      app: {app_id}
  template:
    metadata:
      labels:
        app: {app_id}
    spec:
      containers:
        - name: {app_id}
          image: {registry}/{app_id}:{version}
          ports:
            - containerPort: {inner_port}
          env:
            - name: PORT
              value: "{inner_port}"
            - name: APP_PREFIX
              value: "/app/{app_id}"
          resources:
            requests:
              memory: "256Mi"
              cpu: "250m"
            limits:
              memory: "512Mi"
              cpu: "1000m"
          securityContext:
            runAsNonRoot: true
            runAsUser: 1000
            readOnlyRootFilesystem: true
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
          livenessProbe:
            httpGet:
              path: /
              port: {inner_port}
            initialDelaySeconds: 10
            periodSeconds: 30
          readinessProbe:
            httpGet:
              path: /
              port: {inner_port}
            initialDelaySeconds: 5
            periodSeconds: 10
      restartPolicy: Always

---
apiVersion: v1
kind: Service
metadata:
  name: {app_id}
  namespace: publish
spec:
  type: ClusterIP
  selector:
    app: {app_id}
  ports:
    - port: 80
      targetPort: {inner_port}
      protocol: TCP

---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: {app_id}
  namespace: publish
  annotations:
    nginx.ingress.kubernetes.io/rewrite-target: /$2
    nginx.ingress.kubernetes.io/proxy-body-size: "10m"
spec:
  ingressClassName: nginx
  rules:
    - host: {ingress_host}
      http:
        paths:
          - path: /app/{app_id}(/|$)(.*)
            pathType: ImplementationSpecific
            backend:
              service:
                name: {app_id}
                port:
                  number: 80
```

### 详细命令

**步骤 4：构建并推送镜像：**

```bash
# 构建镜像
docker build -t {registry}/{app_id}:v{version} .

# 推送到镜像仓库
docker push {registry}/{app_id}:v{version}
```

**步骤 6：应用资源清单：**

```bash
# 应用 Deployment + Service + Ingress
kubectl --kubeconfig {kubeconfig_path} apply -f deploy-{app_id}.yaml
```

**步骤 7：等待 Rollout：**

```bash
# 等待 Deployment 滚动更新完成
kubectl --kubeconfig {kubeconfig_path} -n {namespace} \
  rollout status deployment/{app_id} --timeout=120s
```

## 健康检查

| 检查项 | 命令 |
|--------|------|
| Pod 状态 | `kubectl -n {namespace} get pods -l app={app_id}` |
| Deployment 状态 | `kubectl -n {namespace} rollout status deployment/{app_id}` |
| Service 端点 | `kubectl -n {namespace} get endpoints {app_id}` |
| Ingress 路由 | `curl -s -o /dev/null -w '%{http_code}' http://{ingress_host}/app/{app_id}/` |

```bash
# 健康检查（通过 Ingress 路径）
curl -s -o /dev/null -w '%{http_code}' http://{ingress_host}/app/{app_id}/

# 检查 Pod 就绪状态
kubectl --kubeconfig {kubeconfig_path} -n {namespace} \
  wait --for=condition=ready pod -l app={app_id} --timeout=60s
```

## 应用管理

| 命令 | 说明 | 执行方式 |
|------|------|---------|
| `/publish stop` | 停止应用 | `kubectl scale deployment {app_id} --replicas=0` |
| `/publish restart` | 重启应用 | `kubectl rollout restart deployment {app_id}` |
| `/publish logs` | 查看日志 | `kubectl logs deployment/{app_id} --tail=100` |
| `/publish remove` | 删除应用 | `kubectl delete deployment,service,ingress {app_id}` |
| `/publish list` | 列出应用 | `kubectl get deployments -l app` |

**删除应用完整流程：**

```bash
# 删除 Deployment + Service + Ingress
kubectl --kubeconfig {kubeconfig_path} -n {namespace} \
  delete deployment {app_id}
kubectl --kubeconfig {kubeconfig_path} -n {namespace} \
  delete service {app_id}
kubectl --kubeconfig {kubeconfig_path} -n {namespace} \
  delete ingress {app_id}
```

## 重新部署

```bash
# 1. 构建并推送新镜像
docker build -t {registry}/{app_id}:v{new_version} .
docker push {registry}/{app_id}:v{new_version}

# 2. 更新 Deployment 镜像版本
kubectl --kubeconfig {kubeconfig_path} -n {namespace} \
  set image deployment/{app_id} {app_id}={registry}/{app_id}:v{new_version}

# 3. 等待滚动更新完成
kubectl --kubeconfig {kubeconfig_path} -n {namespace} \
  rollout status deployment/{app_id} --timeout=120s

# 4. Ingress 路由无需修改（路径不变）
# 5. 健康检查
```

> K8s 原生支持滚动更新和自动回滚。如 rollout 失败，可执行 `kubectl rollout undo deployment/{app_id}` 回滚到上一版本。

## URL 格式

```
http://{ingress_host}/app/{app_id}/
```

| 示例 | 值 |
|------|-----|
| ingress_host | apps.example.com |
| app_id | app-001 |
| 完整 URL | http://apps.example.com/app/app-001/ |

## 数据库支持

如需数据库，使用 K8s StatefulSet + PersistentVolume：

```yaml
---
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: {app_id}-db
  namespace: publish
spec:
  serviceName: {app_id}-db
  replicas: 1
  template:
    spec:
      containers:
        - name: postgres
          image: postgres:16-alpine
          env:
            - name: POSTGRES_USER
              value: appuser
            - name: POSTGRES_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: {app_id}-db-secret
                  key: password
            - name: POSTGRES_DB
              value: appdb
          volumeMounts:
            - name: data
              mountPath: /var/lib/postgresql/data
  volumeClaimTemplates:
    - metadata:
        name: data
      spec:
        accessModes: ["ReadWriteOnce"]
        resources:
          requests:
            storage: 1Gi
```

> 建议生产环境使用外部数据库服务（如云数据库 RDS），而非 K8s StatefulSet。

## 与核心 Docker 策略对比

| 对比项 | Docker 容器策略（核心） | Kubernetes 策略 |
|--------|----------------------|-----------------|
| 容器编排 | docker run / docker compose | K8s Deployment |
| 路由 | Nginx 容器 + location 块 | K8s Ingress |
| 健康检查 | curl + 重试 | K8s livenessProbe/readinessProbe |
| 滚动更新 | 停止旧容器 → 启动新容器 | K8s 原生滚动更新 |
| 自动回滚 | 不支持（MVP） | K8s 原生支持 |
| 自动扩缩容 | 不支持 | K8s HPA |
| 自愈能力 | --restart unless-stopped | K8s 自动重启 Pod |
| 运维复杂度 | 低 | 高（需 K8s 运维经验） |

> **适用建议**：单台服务器、简单应用推荐使用核心 Docker 策略。多节点集群、需要高可用和弹性伸缩的场景推荐使用 Kubernetes 策略。
