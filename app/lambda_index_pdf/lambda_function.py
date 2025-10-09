import os
import json
import boto3
import urllib.request
from datetime import datetime
from typing import Dict, List, Optional
import time
import logging

# Configure logging
logger = logging.getLogger()
logger.setLevel(logging.INFO)

# AWS Clients (initialize once)
s3 = boto3.client('s3', region_name='sa-east-1')
bedrock = boto3.client('bedrock-runtime', region_name='sa-east-1')

# Configuration from environment
CHROMA_URL = os.environ["CHROMA_URL"]
TENANT = os.environ.get("CHROMA_TENANT", "default_tenant")
DATABASE = os.environ.get("CHROMA_DATABASE", "default_database")
COLLECTION_NAME = os.environ["CHROMA_COLLECTION"]
BEDROCK_MODEL = os.environ["BEDROCK_MODEL"]

# Performance constants
CHUNK_SIZE = 4000  # Increased for better throughput
MAX_RETRIES = 2    # Reduced for faster failure
REQUEST_TIMEOUT = 20

# Cache
_COLLECTION_UUID = None

def get_collection_uuid() -> Optional[str]:
    """Get collection UUID with simple caching"""
    global _COLLECTION_UUID
    if _COLLECTION_UUID:
        return _COLLECTION_UUID
    
    try:
        url = f"http://{CHROMA_URL}:8000/api/v2/tenants/{TENANT}/databases/{DATABASE}/collections"
        req = urllib.request.Request(url)
        
        with urllib.request.urlopen(req, timeout=REQUEST_TIMEOUT) as resp:
            collections = json.loads(resp.read().decode())
            
            for collection in collections:
                if collection.get("name") == COLLECTION_NAME:
                    _COLLECTION_UUID = collection.get("id")
                    logger.info(f"Collection UUID: {_COLLECTION_UUID}")
                    return _COLLECTION_UUID
        
        # Create if doesn't exist
        return create_collection()
        
    except Exception as e:
        logger.error(f"Failed to get collection UUID: {e}")
        return None

def create_collection() -> Optional[str]:
    """Create collection with minimal payload"""
    global _COLLECTION_UUID
    try:
        url = f"http://{CHROMA_URL}:8000/api/v2/tenants/{TENANT}/databases/{DATABASE}/collections"
        payload = json.dumps({"name": COLLECTION_NAME}).encode()
        
        req = urllib.request.Request(url, data=payload, headers={"Content-Type": "application/json"}, method="POST")
        
        with urllib.request.urlopen(req, timeout=REQUEST_TIMEOUT) as resp:
            data = json.loads(resp.read().decode())
            _COLLECTION_UUID = data.get("id")
            logger.info(f"Created collection: {_COLLECTION_UUID}")
            return _COLLECTION_UUID
            
    except Exception as e:
        logger.error(f"Failed to create collection: {e}")
        return None

def create_embedding(text: str) -> Optional[List[float]]:
    """Create embedding with fast retry logic"""
    for attempt in range(MAX_RETRIES):
        try:
            body = json.dumps({
                "inputText": text,
                "dimensions": 1024,
                "normalize": True
            })
            
            response = bedrock.invoke_model(
                modelId=BEDROCK_MODEL,
                body=body,
                contentType="application/json",
                accept="application/json"
            )
            
            result = json.loads(response["body"].read())
            embedding = result.get("embedding")
            
            if embedding and len(embedding) == 1024:
                return embedding
                
        except Exception as e:
            logger.warning(f"Embedding attempt {attempt + 1} failed: {e}")
            if attempt < MAX_RETRIES - 1:
                time.sleep(1)  # Short delay
    
    logger.error("All embedding attempts failed")
    return None

def index_chunk(doc_id: str, embedding: List[float], content: str, chunk_index: int) -> bool:
    """Index chunk with optimized payload"""
    collection_uuid = get_collection_uuid()
    if not collection_uuid:
        return False
    
    for attempt in range(MAX_RETRIES):
        try:
            url = f"http://{CHROMA_URL}:8000/api/v2/tenants/{TENANT}/databases/{DATABASE}/collections/{collection_uuid}/add"
            
            payload = {
                "ids": [f"{doc_id}_{chunk_index:03d}"],  # Shorter IDs
                "embeddings": [embedding],
                "documents": [content[:800]],  # Smaller content
                "metadatas": [{
                    "source": doc_id,
                    "idx": chunk_index,
                    "ts": datetime.utcnow().isoformat() + "Z"
                }]
            }
            
            req = urllib.request.Request(
                url,
                data=json.dumps(payload).encode(),
                headers={"Content-Type": "application/json"},
                method="POST"
            )
            
            with urllib.request.urlopen(req, timeout=REQUEST_TIMEOUT) as resp:
                resp.read()  # Consume response quickly
                return True
                
        except Exception as e:
            logger.warning(f"Index attempt {attempt + 1} failed for chunk {chunk_index}: {e}")
            if attempt < MAX_RETRIES - 1:
                time.sleep(1)
    
    return False

def extract_text_from_pdf(bucket: str, key: str) -> Optional[str]:
    """Fast PDF text extraction"""
    local_path = f"/tmp/{os.path.basename(key)}"
    
    try:
        # Quick validation
        s3.head_object(Bucket=bucket, Key=key)
        logger.info(f"Downloading: s3://{bucket}/{key}")
        
        # Download
        s3.download_file(bucket, key, local_path)
        
        # Simple text extraction
        with open(local_path, "rb") as f:
            return f.read().decode("latin1", errors="ignore")
            
    except Exception as e:
        logger.error(f"PDF processing failed: {e}")
        return None
    finally:
        if os.path.exists(local_path):
            os.remove(local_path)

def chunk_text(text: str, chunk_size: int = CHUNK_SIZE) -> List[str]:
    """Efficient text chunking"""
    if len(text) <= chunk_size:
        return [text]
    
    return [text[i:i + chunk_size] for i in range(0, len(text), chunk_size)]

def handler(event: dict, context) -> dict:
    """
    Optimized Lambda handler - Fast and reliable
    """
    start_time = time.time()
    
    # Input validation
    bucket = event.get("bucket") or os.environ.get("S3_BUCKET")
    key = event.get("key")
    
    if not bucket or not key:
        return error_response("Missing bucket or key parameters")
    
    logger.info(f"Starting indexing: s3://{bucket}/{key}")
    
    try:
        # Step 1: Extract text
        text = extract_text_from_pdf(bucket, key)
        if not text:
            return error_response("Failed to extract text from PDF")
        
        logger.info(f"Text extracted: {len(text):,} characters")
        
        # Step 2: Chunk text
        chunks = chunk_text(text)
        total_chunks = len(chunks)
        logger.info(f"Text chunked: {total_chunks} chunks")
        
        # Step 3: Process chunks efficiently
        successful = 0
        failed_chunks = []
        
        for i, chunk in enumerate(chunks):
            # Check timeout with buffer
            if context and context.get_remaining_time_in_millis() < 120000:  # 2 minutes buffer
                logger.warning("Lambda timeout approaching - stopping")
                break
            
            # Progress logging (every 20 chunks or 10%)
            if (i + 1) % 20 == 0 or (i + 1) == total_chunks:
                progress = (i + 1) / total_chunks * 100
                logger.info(f"Progress: {i+1}/{total_chunks} ({progress:.1f}%)")
            
            # Create embedding
            embedding = create_embedding(chunk)
            if not embedding:
                failed_chunks.append(i)
                continue
            
            # Index to ChromaDB
            if index_chunk(key, embedding, chunk, i):
                successful += 1
            else:
                failed_chunks.append(i)
            
            # Minimal pacing
            if i % 5 == 0:  # Only sleep every 5 chunks
                time.sleep(0.1)
        
        # Step 4: Build response
        processing_time = time.time() - start_time
        success_rate = (successful / total_chunks) * 100
        
        response = {
            "status": "success",
            "document": key,
            "results": {
                "total_chunks": total_chunks,
                "successful": successful,
                "failed": len(failed_chunks),
                "success_rate": f"{success_rate:.1f}%",
                "processing_time": f"{processing_time:.2f}s",
                "throughput": f"{(total_chunks/processing_time):.1f} chunks/s"
            },
            "collection_uuid": get_collection_uuid()
        }
        
        # Beautiful print
        print_summary(response)
        
        return {
            "statusCode": 200,
            "body": json.dumps(response, indent=2)
        }
        
    except Exception as e:
        logger.error(f"Indexing failed: {e}")
        return error_response(str(e))

def error_response(message: str) -> dict:
    """Quick error response"""
    return {
        "statusCode": 500,
        "body": json.dumps({
            "status": "error",
            "error": message,
            "timestamp": datetime.utcnow().isoformat() + "Z"
        })
    }

def print_summary(response: dict):
    """Clean, professional summary"""
    results = response["results"]
    
    print("\n" + "="*50)
    print("📊 INDEXING SUMMARY")
    print("="*50)
    print(f"Document: {response['document']}")
    print(f"Chunks: {results['total_chunks']} total")
    print(f"Results: {results['successful']} ✅ | {results['failed']} ❌")
    print(f"Success Rate: {results['success_rate']}")
    print(f"Performance: {results['throughput']}")
    print(f"Time: {results['processing_time']}")
    print("="*50)