"""
Load a model's predict.py from its own folder.

Every model folder in ml/ has a file called predict.py, so a normal `import predict`
would return the same module for all of them. Here each one is loaded from its file
path under a unique module name.
"""
import importlib.util
import sys
from pathlib import Path


def load_predict(model_dir: Path, module_name: str):
    """Return the predict(text) function of <model_dir>/predict.py."""
    if module_name in sys.modules:
        return sys.modules[module_name].predict
    # The model's helper modules (preprocess, features, text_utils ...) must be importable
    if str(model_dir) not in sys.path:
        sys.path.insert(0, str(model_dir))
    spec = importlib.util.spec_from_file_location(module_name, model_dir / "predict.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[module_name] = module
    spec.loader.exec_module(module)   # this loads the saved model files
    return module.predict
