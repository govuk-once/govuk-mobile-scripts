# GOV.UK Mobile Scripts

## Local Development

```shell
docker build -t mobile-scripts .

docker run --rm -it -v ${PWD}:/code mobile-scripts /bin/bash

bundle exec rake --tasks # list all available tasks

bundle exec rake <task-name> # run a specific task
```