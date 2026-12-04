# Docker Stack Deploy

GitHub Action and Docker image used to deploy a Docker stack on a Docker Swarm.

## Configuration options

| GitHub Action Input       | Environment Variable      | Summary                                                                                                                                                     | Required | Default Value |
| ------------------------- | ------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- | -------- | ------------- |
| `registry`                | `REGISTRY`                | Specify which container registry to login to.                                                                                                               |          |
| `username`                | `USERNAME`                | Container registry username.                                                                                                                                |          |               |
| `password`                | `PASSWORD`                | Container registry password.                                                                                                                                |          |               |
| `remote_host`             | `REMOTE_HOST`             | Hostname or address of the machine running the Docker Swarm manager node                                                                                    | ✅       |               |
| `remote_port`             | `REMOTE_PORT`             | SSH port to connect on the the machine running the Docker Swarm manager node.                                                                               |          | **22**        |
| `remote_user`             | `REMOTE_USER`             | User with SSH and Docker privileges on the machine running the Docker Swarm manager node.                                                                   | ✅       |               |
| `with_cert`               | `WITH_CERT`               | Use for CA keys.                                                                                                                                            |          | **false**     |
| `remote_private_key`      | `REMOTE_PRIVATE_KEY`      | Private key used for ssh authentication.                                                                                                                    | ✅       |               |
| `remote_private_key_cert` | `REMOTE_PRIVATE_KEY_CERT` | Private key certificate used for ssh authentication.                                                                                                        |          |               |
| `deploy_timeout`          | `DEPLOY_TIMEOUT`          | Seconds, to wait until the deploy finishes                                                                                                                  |          | **600**       |
| `stack_file`              | `STACK_FILE`              | Path to the stack file used in the deploy. You can write multiple stack files separated by comma (e.g. stack1.yml,stack2.yml) for the docker merge/override | ✅       |               |
| `stack_name`              | `STACK_NAME`              | Name of the stack to be deployed.                                                                                                                           | ✅       |               |
| `stack_param`             | `STACK_PARAM`             | Additional parameter (env var) to be passed to the stack.                                                                                                   |          |               |
| `env_file`                | `ENV_FILE`                | Additional environment variables to be passed to the stack.                                                                                                 |          |               |
| `auto_config_names`       | `AUTO_CONFIG_NAMES`       | Name file based configs after their content hash. See [Automatic config names](#automatic-config-names).                                                    |          | **false**     |
| `prune_keep`              | `PRUNE_KEEP`              | After a successful deploy keep only the newest N auto named configs per key. `0` disables pruning.                                                          |          | **0**         |
| `debug`                   | `DEBUG`                   | Verbose logging                                                                                                                                             |          | **0**         |

## Automatic config names

With `auto_config_names: true` every config that has a `file:` and no explicit `name:` is deployed
as `<stack>_<key>-<first 10 chars of sha256>`:

```yaml
configs:
  service-conf:
    file: ./service.conf # deployed as stack_service-conf-1a2b3c4d5e
```

Each generated config carries these labels:

| Label                              | Value                                                |
| ---------------------------------- | ---------------------------------------------------- |
| `docker-stack-deploy.key`          | Key in the stack file (`service-conf`)               |
| `docker-stack-deploy.content-hash` | Full sha256 of the file                              |
| `docker-stack-deploy.git-sha`      | `GITHUB_SHA` of the run that first created it        |
| `docker-stack-deploy.run`          | `GITHUB_RUN_NUMBER` of the run that first created it |

### History

After every deploy the action prints the history, oldest first:

```
History of configs in stack mystack (oldest first):
KEY                      CREATED              NAME                                             GIT SHA      RUN
service-conf                2026-12-01T09:12:44Z stack_service-conf-1a2b3c4d5e                     4f1c2e9a7b3d 41
service-conf                2026-12-03T15:02:10Z stack_service-conf-9f8e7d6c5b                     a07be1c2d3e4 57
```

The same list is available from any manager node:

```shell
docker config ls --filter label=com.docker.stack.namespace=mystack \
  --filter label=docker-stack-deploy.key=service-conf \
  --format '{{.CreatedAt}}\t{{.Name}}' | sort
```

Use `git log -p <git-sha> -- psql.conf` to see what changed. Reverted content keeps the date and
commit of its first deploy.

### Pruning

With `prune_keep: 3` only the three newest configs per key are kept. Configs still used by
a service are never removed.

## Using the GitHub Action

Add a workflow file under `.gitea/workflows/` (Gitea Actions) or `.github/workflows/` (GitHub Actions) and configure it with the options above.

### Examples

#### Deploying public images

```yaml
name: Deploy Staging

on:
  push:
    branches:
      - main

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout codebase
        uses: actions/checkout@v4

      - name: Deploy
        uses: https://gitea.likablehair.it/Likablehair/docker-stack-deploy@v1.3.0
        with:
          remote_host: ${{ secrets.REMOTE_HOST }}
          remote_user: ${{ secrets.REMOTE_USER }}
          remote_private_key: ${{ secrets.REMOTE_PRIVATE_KEY }}
          stack_file: "stacks/plone.yml"
          stack_name: "plone-staging"
          auto_config_names: "true"
          prune_keep: "5"
```

### Deploying private images

The registry credentials are forwarded to the Swarm nodes so they can pull private images.

```yaml
name: Deploy Live

on:
  push:
    tags:
      - "*.*.*"

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout codebase
        uses: actions/checkout@v4

      - name: Deploy
        uses: https://gitea.likablehair.it/Likablehair/docker-stack-deploy@v1.3.0
        with:
          registry: "cr.likablehair.it"
          username: ${{ secrets.REGISTRY_USERNAME }}
          password: ${{ secrets.REGISTRY_PASSWORD }}
          remote_host: ${{ secrets.REMOTE_HOST }}
          remote_user: ${{ secrets.REMOTE_USER }}
          remote_private_key: ${{ secrets.REMOTE_PRIVATE_KEY }}
          stack_file: "stacks/app.yml"
          stack_name: "app-live"
```

### Merging multiple stack files

Use a shared base file plus environment-specific overrides:

```yaml
      - name: Deploy
        uses: https://gitea.likablehair.it/Likablehair/docker-stack-deploy@v1.3.0
        with:
          remote_host: ${{ secrets.REMOTE_HOST }}
          remote_user: ${{ secrets.REMOTE_USER }}
          remote_private_key: ${{ secrets.REMOTE_PRIVATE_KEY }}
          stack_file: "stacks/app.yml, stacks/app.prod.yml"
          stack_name: "app-live"
```

This runs `docker stack deploy -c stacks/app.yml -c stacks/app.prod.yml app-live`.

### Passing variables to the stack file

Write the variables to a file in the workspace and point `env_file` to it:

```yaml
      - name: Prepare environment
        run: |
          echo "IMAGE_TAG=${{ github.ref_name }}" > .env.deploy
          echo "DB_PASSWORD=${{ secrets.DB_PASSWORD }}" >> .env.deploy

      - name: Deploy
        uses: https://gitea.likablehair.it/Likablehair/docker-stack-deploy@v1.3.0
        with:
          remote_host: ${{ secrets.REMOTE_HOST }}
          remote_user: ${{ secrets.REMOTE_USER }}
          remote_private_key: ${{ secrets.REMOTE_PRIVATE_KEY }}
          stack_file: "stacks/app.yml"
          stack_name: "app-live"
          env_file: ".env.deploy"
```

In `stacks/app.yml` you can then reference `${IMAGE_TAG}` and `${DB_PASSWORD}`.

### Authenticating with an SSH certificate

```yaml
        with:
          # ...
          remote_private_key: ${{ secrets.REMOTE_PRIVATE_KEY }}
          with_cert: "true"
          remote_private_key_cert: ${{ secrets.REMOTE_PRIVATE_KEY_CERT }}
```

## Using the Docker image

The image `cr.likablehair.it/docker-stack-deploy` can be used directly, passing the configuration options as environment variables. Mount the directory containing your stack file(s) at `/github/workspace` (the working directory); relative paths are resolved from there.

### Local machine

Create a file named `.env_deploy`:

```dotenv
REGISTRY=cr.likablehair.it
USERNAME=foo_usr
PASSWORD=averylargepasswordortoken
REMOTE_HOST=192.168.17.2
REMOTE_PORT=22
REMOTE_USER=user
STACK_FILE=path/to/stack.yml
STACK_NAME=mystack
DEBUG=1
```

Run the following command:

```shell
docker run --rm \
  -v "$(pwd)":/github/workspace \
  --env-file=.env_deploy \
  -e REMOTE_PRIVATE_KEY="$(cat ~/.ssh/id_ed25519)" \
  cr.likablehair.it/docker-stack-deploy:latest
```

### GitLab CI

On your GitLab project, go to `Settings -> CI/CD` and add the environment variables under **Variables**.

Then add a `deploy` job to your `.gitlab-ci.yml`:

```yaml
deploy:
  stage: deploy
  image: docker:27
  services:
    - docker:27-dind
  variables:
    DEPLOY_IMAGE: cr.likablehair.it/docker-stack-deploy:latest
  script:
    - docker run --rm
      -v "$(pwd)":/github/workspace
      -v /var/run/docker.sock:/var/run/docker.sock
      -e REGISTRY=${REGISTRY}
      -e USERNAME=${USERNAME}
      -e PASSWORD=${PASSWORD}
      -e REMOTE_HOST=${REMOTE_HOST}
      -e REMOTE_PORT=${REMOTE_PORT}
      -e REMOTE_USER=${REMOTE_USER}
      -e REMOTE_PRIVATE_KEY="${REMOTE_PRIVATE_KEY}"
      -e STACK_FILE=${STACK_FILE}
      -e STACK_NAME=${STACK_NAME}
      -e DEBUG=1
      ${DEPLOY_IMAGE}
```

## Contribute

- [Issue Tracker](https://github.com/kitconcept/docker-stack-deploy/issues)
- [Source Code](https://github.com/kitconcept/docker-stack-deploy/)
- [Documentation](https://github.com/kitconcept/docker-stack-deploy/)

Please **DO NOT** commit to version branches directly. Even for the smallest and most trivial fix.

**ALWAYS** open a pull request and ask somebody else to merge your code. **NEVER** merge it yourself.

## Credits

This project is a fork of [kitconcept/docker-stack-deploy](https://github.com/kitconcept/docker-stack-deploy) by [kitconcept GmbH](https://kitconcept.com).

It bundles the `docker-stack-wait` script by Brandon Mitchell, available on [GitHub](https://github.com/sudo-bmitch/docker-stack-wait).

The logo is based on the [rocket icon](https://freeicons.io/seo/rocket-icon-24668#).

The logo is based on [rocket icon](https://freeicons.io/seo/rocket-icon-24668#).

## License

Licensed under the [MIT License](./LICENSE).
