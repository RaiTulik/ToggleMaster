locals {
  # Mesmo valor que esta nos arquivos argocd/application-*.yaml.
  placeholder_repo = "https://github.com/SEU_USUARIO/SEU_REPOSITORIO.git"
  pasta_argocd     = "${path.module}/../../../argocd"
  applications     = fileset(local.pasta_argocd, "application-*.yaml")
}

resource "helm_release" "ingress_nginx" {
  name             = "ingress-nginx"
  repository       = "https://kubernetes.github.io/ingress-nginx"
  chart            = "ingress-nginx"
  version          = var.ingress_nginx_chart_version
  namespace        = "ingress-nginx"
  create_namespace = true
  timeout          = 600

  set {
    name  = "controller.service.type"
    value = "LoadBalancer"
  }
}

resource "helm_release" "metrics_server" {
  name       = "metrics-server"
  repository = "https://kubernetes-sigs.github.io/metrics-server/"
  chart      = "metrics-server"
  version    = var.metrics_server_chart_version
  namespace  = "kube-system"
  timeout    = 600
}

# Acesso ao ArgoCD por kubectl port-forward (Service ClusterIP, sem LoadBalancer extra).
resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.argocd_chart_version
  namespace        = "argocd"
  create_namespace = true
  timeout          = 900

  set {
    name  = "server.service.type"
    value = "ClusterIP"
  }
}

# Credencial do repositorio privado: so existe se um token for informado.
resource "kubernetes_secret_v1" "argocd_repo" {
  count = nonsensitive(var.gitops_repo_token != "") ? 1 : 0

  metadata {
    name      = "togglemaster-repo"
    namespace = "argocd"
    labels    = { "argocd.argoproj.io/secret-type" = "repository" }
  }

  data = {
    type     = "git"
    url      = var.gitops_repo_url
    username = var.gitops_repo_username
    password = var.gitops_repo_token
  }

  depends_on = [helm_release.argocd]
}

# Applications: o placeholder do repoURL e a revisao saem das variaveis.
resource "kubectl_manifest" "applications" {
  for_each = local.applications

  yaml_body = replace(
    replace(
      file("${local.pasta_argocd}/${each.value}"),
      local.placeholder_repo,
      var.gitops_repo_url,
    ),
    "targetRevision: main",
    "targetRevision: ${var.gitops_revision}",
  )

  depends_on = [helm_release.argocd, kubernetes_secret_v1.argocd_repo]
}
